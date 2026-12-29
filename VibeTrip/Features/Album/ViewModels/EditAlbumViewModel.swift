//
//  EditAlbumViewModel.swift
//  VibeTrip
//
//  Created by CHOI on 4/5/26.
//

import UIKit
import Combine

// 수정 저장 이후 화면 전환/갱신 분기를 위한 결과 타입
enum EditAlbumSaveOutcome {
    case regenerated
    case metadataUpdated
}

// MARK: - EditAlbumViewModel

@MainActor
final class EditAlbumViewModel: ObservableObject {

    // MARK: - Published (편집 필드)

    @Published var selectedImage: UIImage? = nil    // nil: 이미지 미변경 (미전송)
    @Published var albumTitle: String = ""
    @Published var destination: String = ""
    @Published var startDate: Date = Date()
    @Published var endDate: Date = Date()
    @Published var hasDateSelected: Bool = false    // 날짜 선택 완료 여부
    @Published var regenerateMusic: Bool = false
    @Published var lyricsOption: LyricsOption = .exclude
    @Published var vocalGender: VocalGender? = nil
    @Published var selectedGenre: AlbumGenre? = nil
    @Published var commentary: String = ""

    // MARK: - Published (UI 상태)

    @Published private(set) var isLoading: Bool = false
    @Published var toastMessage: String? = nil
    // 오늘 음악 생성 횟수 (조회 전이거나 실패하면 nil -> 안내 없이 진행)
    @Published private(set) var musicQuota: MusicQuota? = nil
    // 횟수 초과로 음악은 재생성하지 못하고 앨범 정보만 저장된 경우의 안내 팝업
    @Published private(set) var isMetadataOnlySavedAlertPresented: Bool = false

    // MARK: - 원본 스냅샷 (hasChanges 비교용)

    private var originalTitle: String = ""
    private var originalDestination: String = ""
    private var originalStartDate: Date = Date()
    private var originalEndDate: Date = Date()
    private var originalRegenerateMusic: Bool = false
    private var originalLyricsOption: LyricsOption = .exclude
    private var originalVocalGender: VocalGender? = nil
    private var originalGenre: AlbumGenre? = nil
    private var originalCommentary: String = ""

    // 기존 커버 이미지 URL (미리보기/유효성 판단용)
    private(set) var coverImageUrl: URL? = nil

    // MARK: - Dependencies

    private let albumId: Int
    private let albumService: AlbumServiceProtocol
    private let quotaService: MusicQuotaServiceProtocol
    private let analytics: AnalyticsServiceProtocol
    let onSaved: (EditAlbumSaveOutcome) -> Void

    // MARK: - Computed

    // 서버 전송 대상 필드 기준
    var hasChanges: Bool {
        selectedImage != nil
        || albumTitle != originalTitle
        || destination != originalDestination
        || startDate != originalStartDate
        || endDate != originalEndDate
        || regenerateMusic != originalRegenerateMusic
        || lyricsOption != originalLyricsOption
        || vocalGender != originalVocalGender
        || selectedGenre != originalGenre
        || commentary != originalCommentary
    }

    // 앨범 제목 최대 글자 수
    // - 다른 언어로 만든 긴 제목이 화면을 여는 것만으로 잘리지 않도록 저장된 제목 길이까지 허용
    var maxTitleLength: Int {
        max(AppLanguage.current.albumTitleMaxLength, originalTitle.count)
    }

    var isValid: Bool {
        let hasPhoto = selectedImage != nil || coverImageUrl != nil
        let hasTitle = !albumTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasDestination = !destination.trimmingCharacters(in: .whitespaces).isEmpty
        let hasVocalIfNeeded = !regenerateMusic || lyricsOption == .exclude || vocalGender != nil
        return hasPhoto && hasTitle && hasDestination && hasDateSelected && hasVocalIfNeeded
    }

    // MARK: - Init

    nonisolated init(
        albumId: Int,
        albumService: AlbumServiceProtocol = AlbumService(),
        quotaService: MusicQuotaServiceProtocol = MusicQuotaService(),
        analytics: AnalyticsServiceProtocol,
        onSaved: @escaping (EditAlbumSaveOutcome) -> Void
    ) {
        self.albumId = albumId
        self.albumService = albumService
        self.quotaService = quotaService
        self.analytics = analytics
        self.onSaved = onSaved
    }

    // MARK: - Load (Pre-fill)

    func load() async {
        guard let detail = try? await albumService.fetchAlbum(albumId: albumId) else { return }

        coverImageUrl = detail.coverImageUrl

        // "yyyy-MM-dd" 파싱
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let start = formatter.date(from: detail.travelStartDate) ?? Date()
        let end = formatter.date(from: detail.travelEndDate) ?? Date()

        let lyricsOpt: LyricsOption = detail.withLyrics ? .include : .exclude

        // 편집 상태 초기화
        albumTitle = detail.title ?? ""
        destination = detail.region
        startDate = start
        endDate = end
        hasDateSelected = true
        regenerateMusic = false
        lyricsOption = lyricsOpt
        vocalGender = detail.vocalGender
        selectedGenre = detail.genre
        commentary = detail.comment ?? ""

        // 원본 스냅샷 저장
        originalTitle = albumTitle
        originalDestination = destination
        originalStartDate = startDate
        originalEndDate = endDate
        originalRegenerateMusic = regenerateMusic
        originalLyricsOption = lyricsOption
        originalVocalGender = vocalGender
        originalGenre = selectedGenre
        originalCommentary = commentary
    }

    // MARK: - Music Regeneration

    // 화면 진입 시 오늘 횟수 조회 (실패하면 막지 않음, 실제 제한은 재생성 요청 시 서버에서 적용)
    func loadMusicQuota() async {
        musicQuota = try? await quotaService.fetchQuota()
    }

    // 음악 재생성 여부 선택: 오늘 횟수를 모두 사용했으면 재생성을 선택하지 않고 안내
    func selectRegenerateMusic(_ isSelected: Bool) {
        if isSelected, let musicQuota, musicQuota.isExhausted {
            toastMessage = musicQuota.remainingGuide
            return
        }
        regenerateMusic = isSelected
    }

    // MARK: - Submit

    func submitEdit() async {
        guard !isLoading else { return }
        guard isValid else {
            toastMessage = String(localized: "필수 입력 항목을 모두 입력해 주세요.")
            return
        }
        isLoading = true
        defer { isLoading = false }

        do {
            // 사진을 바꾼 경우에만 전송 (재생성은 저장된 커버를 그대로 분석)
            let photoData = selectedImage?.albumCoverUploadData()

            let request = AlbumUpdateRequest(
                photoData: photoData,
                title: albumTitle,
                location: destination,
                startDate: startDate,
                endDate: endDate,
                lyricsOption: lyricsOption,
                vocalGender: vocalGender,
                genre: selectedGenre ?? (lyricsOption == .include ? .pop : .loFi),
                regenerateMusic: regenerateMusic,
                comment: commentary
            )
            try await albumService.updateAlbum(albumId: String(albumId), request: request)
            // 앨범 수정 완료 추적: music_regenerated 파라미터로 음악 재생성 여부 구분 (만족도 추정)
            analytics.log(.albumEditComplete, parameters: [
                .musicRegenerated: regenerateMusic
            ])
            onSaved(regenerateMusic ? .regenerated : .metadataUpdated)
        } catch AlbumError.dailyLimitExceeded {
            // 앨범 정보는 이미 저장됐고 음악 재생성만 거절된 상태
            analytics.log(.albumEditComplete, parameters: [
                .musicRegenerated: false
            ])
            isMetadataOnlySavedAlertPresented = true
        } catch {
            toastMessage = String(localized: "수정에 실패했어요. 다시 시도해 주세요.")
        }
    }

    // 앨범 정보만 저장된 안내 확인: 저장된 정보로 화면 갱신
    func confirmMetadataOnlySaved() {
        isMetadataOnlySavedAlertPresented = false
        onSaved(.metadataUpdated)
    }
}
