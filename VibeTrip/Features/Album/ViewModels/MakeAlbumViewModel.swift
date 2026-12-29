//
//  MakeAlbumViewModel.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import Foundation
import SwiftUI
import UIKit
import Combine

// 앨범 생성 플로우의 입력 상태, 검증, 단계 전환을 담당하는 ViewModel
@MainActor
final class MakeAlbumViewModel: ObservableObject {

    // MARK: - 로딩 화면 에러 상태

    // networkError: 재시도 팝업 / fatalError, limitExceeded: 확인 단일 버튼 팝업
    enum AlbumCreationLoadingError {
        case networkError
        case fatalError
        case limitExceeded
    }

    // MARK: - Input State

    // 사용자가 입력한 앨범 생성 데이터
    @Published var album = MakeAlbumModel()
    
    // 선택한 이미지: 최종 업로드 상태로 유지
    @Published var selectedPhotoData: Data?
    @Published var selectedPhotoImage: UIImage?
    
    // 현재 플로우 단계
    @Published var currentStep: AlbumCreationStep = .requiredInput
    
    // 공통 UI 상태
    @Published var toastMessage: String?
    @Published var isExitAlertPresented = false
    @Published var isDatePickerPresented = false
    @Published var isGenreDescriptionPresented = false

    // 오늘 음악 생성 횟수 (조회 전이거나 실패하면 nil -> 안내 없이 진행)
    @Published private(set) var musicQuota: MusicQuota?
    // 오늘 횟수를 모두 사용한 경우의 안내 팝업
    @Published private(set) var isLimitAlertPresented = false
    
    // 날짜 선택 시트에서 임시 편집 중인 값
    @Published var stagedStartDate = Date()
    @Published var stagedEndDate: Date?
    
    private let albumService: AlbumServiceProtocol
    private let quotaService: MusicQuotaServiceProtocol
    private let analytics: AnalyticsServiceProtocol

    // 네트워크 오류 시 생성 데이터 보관 -> 재시도에 사용
    private var pendingRequest: AlbumCreateRequest?

    // 음악 생성에 실패한 앨범으로 다시 만드는 경우의 이전 앨범 ID
    private(set) var retryAlbumId: Int?
    // 다시 만들기: 이전 앨범 커버 주소 (사진 칸 채우기용)
    private var retryCoverImageUrl: URL?
    private let coverImageLoader: @Sendable (URL) async throws -> Data

    init(
        albumService: AlbumServiceProtocol = AlbumService(),
        quotaService: MusicQuotaServiceProtocol = MusicQuotaService(),
        analytics: AnalyticsServiceProtocol = FirebaseAnalyticsService(),
        retrySource: MakeAlbumRetrySource? = nil,
        coverImageLoader: @escaping @Sendable (URL) async throws -> Data = { url in
            try await URLSession.shared.data(from: url).0
        }
    ) {
        self.albumService = albumService
        self.quotaService = quotaService
        self.analytics = analytics
        self.coverImageLoader = coverImageLoader
        if let retrySource {
            applyRetryInputs(from: retrySource)
        }
    }

    // MARK: - Constants

    private let maximumDestinationCount = 25
    private let maximumCommentaryCount = 500
    private let maximumPhotoBytes = 10 * 1024 * 1024
    
    // 필수 입력 화면 사진 박스에 표시할 썸네일
    var displayedPhotoImage: UIImage? {
        selectedPhotoImage
    }
    
    // 필수 입력 뷰에 입력된 데이터 여부 확인 -> 이탈 팝업 노출 여부 판단
    var hasStartedRequiredInput: Bool {
        selectedPhotoData != nil ||
        !album.travelDestination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        album.startDate != nil ||
        album.endDate != nil ||
        album.vocalGender != nil
    }
    
    // 다음으로 버튼 활성화 조건
    var isRequiredInputValid: Bool {
        guard selectedPhotoData != nil else {
            return false
        }
        
        guard !album.travelDestination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        
        guard album.startDate != nil, album.endDate != nil else {
            return false
        }
        
        if album.lyricsOption == .include {
            return album.vocalGender != nil
        }
        
        return true
    }
    
    // 가사 포함 여부에 따라 장르 목록 분기
    var displayedGenres: [AlbumGenre] {
        album.lyricsOption == .include ? AlbumGenre.vocalGenres : AlbumGenre.instrumentalGenres
    }
    
    // 장르 미선택 상태 안내 문구
    var genreHelperText: String {
        switch album.lyricsOption {
        case .include:
            return String(localized: "미선택 시 장르는 Pop으로 선택됩니다")
        case .exclude:
            return String(localized: "미선택 시 장르는 Lofi로 선택됩니다")
        }
    }
    
    // 생성 시 미선택 장르에 적용할 내부 기본값
    var resolvedGenre: AlbumGenre {
        album.selectedGenre ?? defaultGenre
    }
    
    var defaultGenre: AlbumGenre {
        album.lyricsOption == .include ? .pop : .loFi
    }
    
    // 장르 설명 모달 데이터
    var genreDescriptions: [GenreDescriptionModel] {
        displayedGenres.map { GenreDescriptionModel(genre: $0, description: $0.descriptionText(for: album.lyricsOption)) }
    }
    
    // MARK: - 다시 만들기 (실패한 앨범 정보로 채우기)

    // 이전 커버를 내려받아 사진 칸 채우기
    // - 받는 사이 사용자가 사진을 고른 경우 사용자 사진 유지
    // - 받지 못하면 사진 칸만 비워 둠 (사용자가 직접 선택)
    func loadRetryCoverImage() async {
        guard let url = retryCoverImageUrl, selectedPhotoData == nil else { return }
        guard let data = try? await coverImageLoader(url),
              let image = UIImage(data: data),
              selectedPhotoData == nil else { return }
        selectedPhotoData = data
        selectedPhotoImage = image
    }

    // 실패한 앨범의 입력값 채우기 (화면 표시 전에 적용)
    private func applyRetryInputs(from source: MakeAlbumRetrySource) {
        let detail = source.detail
        retryAlbumId = source.albumId
        retryCoverImageUrl = detail.coverImageUrl

        album.travelDestination = String(detail.region.prefix(maximumDestinationCount))
        album.startDate = Self.retryDateFormatter.date(from: detail.travelStartDate)
        album.endDate = Self.retryDateFormatter.date(from: detail.travelEndDate)
        album.lyricsOption = detail.withLyrics ? .include : .exclude
        album.vocalGender = detail.withLyrics ? detail.vocalGender : nil
        if let genre = detail.genre, displayedGenres.contains(genre) {
            album.selectedGenre = genre
        }
        album.albumCommentary = String((detail.comment ?? "").prefix(maximumCommentaryCount))
    }

    // 다시 만들기에 성공하면 음악 생성에 실패했던 이전 앨범 삭제 (커버 포함)
    // - 이전 앨범은 목록에서 이미 숨겨져 있으므로 삭제에 실패해도 무시
    private func discardRetriedAlbum() async {
        guard let retryAlbumId else { return }
        self.retryAlbumId = nil
        try? await albumService.deleteAlbum(albumId: String(retryAlbumId))
    }

    // 앨범 여행 날짜 형식 ("yyyy-MM-dd")
    private static let retryDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // 선택한 사진의 용량 및 디코딩 가능 여부 검증
    func handleSelectedPhotoData(_ data: Data?) {
        guard let data else {
            return
        }
        
        guard data.count <= maximumPhotoBytes else {
            clearPhotoSelection()
            showToast(String(localized: "10MB보다 작은 사진을 골라주세요."))
            return
        }
        
        guard let image = UIImage(data: data) else {
            clearPhotoSelection()
            showToast(String(localized: "사진을 불러오지 못했어요. 다시 시도해 주세요."))
            return
        }
        
        selectedPhotoData = data
        selectedPhotoImage = image
    }
    
    // 여행지: 25자 제한
    func updateTravelDestination(_ text: String) {
        let limitedText = String(text.prefix(maximumDestinationCount))
        
        if text != limitedText {
            showToast(String(localized: "여행지 이름은 25자까지만 쓸 수 있어요."))
        }
        
        album.travelDestination = limitedText
    }
    
    // 코멘터리: 500자 제한
    func updateAlbumCommentary(_ text: String) {
        let limited = String(text.prefix(maximumCommentaryCount))
        if text != limited {
            showToast(String(localized: "500자 이상 입력 불가해요."))
        }
        album.albumCommentary = limited
    }
    
    // 가사 포함 여부 변경 대응
    func updateLyricsOption(_ option: LyricsOption) {
        let previousGenres = displayedGenres
        album.lyricsOption = option
        
        if option == .exclude {
            album.vocalGender = nil
        }
        
        let newGenres = displayedGenres
        if let selectedGenre = album.selectedGenre,
           !newGenres.contains(selectedGenre),
           previousGenres != newGenres {
            album.selectedGenre = nil
        }
    }
    
    // 같은 장르 다시 누르면 선택 해제
    func toggleGenre(_ genre: AlbumGenre) {
        album.selectedGenre = album.selectedGenre == genre ? nil : genre
    }
    
    // 날짜 선택 시트 오픈 전 입력된 값 staging 상태로 복사
    func presentDatePicker() {
        stagedStartDate = album.startDate ?? Date()
        stagedEndDate = album.endDate ?? album.startDate ?? Date()
        isDatePickerPresented = true
    }
    
    // 시트에서 선택한 날짜 범위 실제 입력 상태 반영
    func applyDateSelection() {
        album.startDate = stagedStartDate
        album.endDate = stagedEndDate ?? stagedStartDate
        isDatePickerPresented = false
    }
    
    // 종료일이 시작일 전일 경우 조정
    func updateStagedStartDate(_ date: Date) {
        stagedStartDate = date
        
        if let stagedEndDate, stagedEndDate < date {
            self.stagedEndDate = date
        }
    }
    
    // 종료일이 시작일 전일 경우: 종료일이 시작일
    func updateStagedEndDate(_ date: Date) {
        if date < stagedStartDate {
            stagedStartDate = date
            stagedEndDate = date
            return
        }
        
        stagedEndDate = date
    }
    
    // MARK: - Music Quota

    // 화면 진입 시 오늘 횟수 조회: 모두 사용했으면 입력 전에 안내
    // - 조회에 실패하면 막지 않음 (실제 제한은 생성 요청 시 서버에서 적용)
    func loadMusicQuota() async {
        guard let quota = try? await quotaService.fetchQuota() else { return }
        musicQuota = quota
        isLimitAlertPresented = quota.isExhausted
    }

    // MARK: - Step Navigation

    // 필수 입력 완료 시 선택 입력 단계로 이동
    func proceedToOptionalStep() {
        guard isRequiredInputValid else {
            showToast(String(localized: "필수 입력 항목을 모두 입력해 주세요."))
            return
        }
        currentStep = .optionalInput
    }

    func returnToRequiredStep() {
        currentStep = .requiredInput
    }

    // MARK: - Album Creation

    // 앨범 생성 요청 진입점: 로딩 단계로 전환 후 API 호출
    // onStarted: LoadingView 노출 트리거
    // onSuccess: 생성 완료(albumId 전달)
    // onNetworkError: 네트워크 오류 시 재시도 클로저 전달
    // onFatalError: 재시도 불가 오류 시 확인 팝업 트리거
    // onLimitExceeded: 하루 횟수를 넘어 거절된 경우 횟수 안내 팝업 트리거
    func submitAlbum(
        onStarted: @escaping () -> Void,
        onSuccess: @escaping (Int) -> Void,
        onNetworkError: @escaping (@escaping () -> Void) -> Void,
        onFatalError: @escaping () -> Void,
        onLimitExceeded: @escaping () -> Void
    ) {
        guard let photoData = selectedPhotoImage?.albumCoverUploadData(),
              let startDate = album.startDate,
              let endDate = album.endDate else { return }

        let request = AlbumCreateRequest(
            photoData: photoData,
            location: album.travelDestination,
            startDate: startDate,
            endDate: endDate,
            lyricsOption: album.lyricsOption,
            vocalGender: album.vocalGender,
            genre: resolvedGenre,
            comment: album.albumCommentary
        )
        pendingRequest = request
        currentStep = .loading
        onStarted()

        Task {
            await performRequest(
                request,
                isRetry: false,
                onSuccess: onSuccess,
                onNetworkError: onNetworkError,
                onFatalError: onFatalError,
                onLimitExceeded: onLimitExceeded
            )
        }
    }

    // 공통 API 실행: 첫 시도/재시도 모두 이 메서드 거침
    private func performRequest(
        _ request: AlbumCreateRequest,
        isRetry: Bool,
        onSuccess: @escaping (Int) -> Void,
        onNetworkError: @escaping (@escaping () -> Void) -> Void,
        onFatalError: @escaping () -> Void,
        onLimitExceeded: @escaping () -> Void
    ) async {
        do {
            let response = try await albumService.createAlbum(request: request)
            onSuccess(response.albumId)
            await discardRetriedAlbum()
        } catch AlbumError.networkError where !isRetry {
            #if DEBUG
            print("[AlbumCreate][Flow] networkError firstAttempt")
            #endif
            // 최초 1회 네트워크 오류만 재시도 허용
            // 재시도 가능 단계의 네트워크 오류 -> 사용자 재시도 흐름에서 fail 카운트 중복 방지를 위해 전송 X
            let retryAction: () -> Void = { [weak self] in
                guard let self, let req = self.pendingRequest else { return }
                Task {
                    await self.performRequest(
                        req,
                        isRetry: true,
                        onSuccess: onSuccess,
                        onNetworkError: onNetworkError,
                        onFatalError: onFatalError,
                        onLimitExceeded: onLimitExceeded
                    )
                }
            }
            onNetworkError(retryAction)
        } catch AlbumError.dailyLimitExceeded {
            // 생성 실패가 아닌 정책에 따른 거절이므로 album_create_fail은 전송하지 않음
            onLimitExceeded()
        } catch {
            #if DEBUG
            print("[AlbumCreate][Flow] fatalError isRetry=\(isRetry) error=\(error)")
            #endif
            // 앨범 생성 API 단계의 최종 실패 추적 (네트워크 재시도 실패 / 서버 오류 / 디코딩 오류 / 기타)
            analytics.log(.albumCreateFail, parameters: [
                .step: AnalyticsStep.albumRequest.rawValue,
                .errorType: Self.analyticsErrorType(for: error).rawValue
            ])
            // networkError 재시도 실패 or serverError or decodingFailed or unknown
            onFatalError()
        }
    }
    
    // 앨범 생성 요청 오류 -> album_create_fail의 error_type 값
    private static func analyticsErrorType(for error: Error) -> AnalyticsErrorType {
        switch error as? AlbumError {
        case .networkError, .timeout:
            return .networkError
        case .serverError:
            return .serverError
        case .unauthorized:
            return .unauthorized
        case .dailyLimitExceeded, .albumNotFound, .unknown, nil:
            return .unknown
        }
    }

    func showToast(_ message: String) {
        toastMessage = message
    }
    
    func consumeToast() {
        toastMessage = nil
    }
    
    // 사진 검증 실패 시
    private func clearPhotoSelection() {
        selectedPhotoData = nil
        selectedPhotoImage = nil
    }
}
