//
//  MakeAlbumViewModelTests.swift
//  VibeTrip
//
//  Created by CHOI on 3/31/26.
//

import XCTest
import UIKit
@testable import VibeTrip

// MARK: - StubAlbumService

// 순서대로 지정한 결과 반환
// results 배열 소진: 마지막 결과를 계속 반환
private final class StubAlbumService: AlbumServiceProtocol {

    var results: [Result<AlbumCreateResponse, Error>]
    private(set) var callCount = 0
    private(set) var lastRequest: AlbumCreateRequest?

    init(results: [Result<AlbumCreateResponse, Error>]) {
        self.results = results
    }

    func createAlbum(request: AlbumCreateRequest) async throws -> AlbumCreateResponse {
        callCount += 1
        lastRequest = request
        // results: 1개 남으면 소비하지 않고 유지 (이후 호출에도 동일 결과 반환)
        let result = results.count > 1 ? results.removeFirst() : results.first!
        switch result {
        case .success(let r): return r
        case .failure(let e): throw e
        }
    }

    func fetchAlbums(cursor: Int?, limit: Int) async throws -> AlbumListPayload { fatalError("미사용") }
    func fetchAlbumLog(albumId: String) async throws -> AlbumLog { fatalError("미사용") }
    func fetchAlbumLogs(albumId: String, cursor: Int?, limit: Int) async throws -> AlbumLogListPayload { fatalError("미사용") }
    func updateAlbum(albumId: String, request: AlbumUpdateRequest) async throws { fatalError("미사용") }
    // 다시 만들기 성공 후 이전 앨범 삭제 기록
    private(set) var deletedAlbumIds: [String] = []
    var deleteError: Error?
    var onDeleteAlbum: (() -> Void)?

    func deleteAlbum(albumId: String) async throws {
        deletedAlbumIds.append(albumId)
        onDeleteAlbum?()
        if let deleteError { throw deleteError }
    }
    func deleteAlbumLog(albumId: String, albumLogId: Int) async throws { fatalError("미사용") }
    func reportMusic(albumId: Int, reason: ReportReason) async throws { fatalError("미사용") }
    func saveLog(request: AlbumLogRequest) async throws { fatalError("미사용") }
    func updateLog(request: AlbumLogUpdateRequest) async throws { fatalError("미사용") }
    func fetchAlbum(albumId: Int) async throws -> AlbumDetail { fatalError("미사용") }
}

// MARK: - MakeAlbumViewModelTests

@MainActor
final class MakeAlbumViewModelTests: XCTestCase {

    var sut: MakeAlbumViewModel!

    override func setUp() async throws {
        try await super.setUp()
    }

    override func tearDown() async throws {
        sut = nil
        try await super.tearDown()
    }

    // MARK: - 헬퍼

    // 지정한 서비스 스텁으로 ViewModel 초기화
    private func makeSUT(
        stub: StubAlbumService,
        analytics: AnalyticsServiceProtocol = MockAnalyticsService()
    ) {
        sut = MakeAlbumViewModel(albumService: stub, analytics: analytics)
    }

    // 실패한 앨범 정보로 채운 ViewModel 초기화
    private func makeRetrySUT(
        stub: StubAlbumService? = nil,
        detail: AlbumDetail? = nil,
        coverImageLoader: @escaping @Sendable (URL) async throws -> Data = { _ in throw URLError(.notConnectedToInternet) }
    ) {
        sut = MakeAlbumViewModel(
            albumService: stub ?? StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]),
            analytics: MockAnalyticsService(),
            retrySource: MakeAlbumRetrySource(
                albumId: RetryConstants.albumId,
                detail: detail ?? Self.makeFailedAlbumDetail()
            ),
            coverImageLoader: coverImageLoader
        )
    }

    private enum RetryConstants {
        static let albumId = 70
        static let coverUrl = URL(string: "https://example.com/cover.jpg")!
    }

    private static func makeFailedAlbumDetail(
        region: String = "제주",
        withLyrics: Bool = true,
        vocalGender: VocalGender? = .female,
        genre: AlbumGenre? = .kPop,
        comment: String? = "바다를 보며 걷던 날"
    ) -> AlbumDetail {
        AlbumDetail(
            title: nil,
            coverImageUrl: RetryConstants.coverUrl,
            region: region,
            travelStartDate: "2026-07-01",
            travelEndDate: "2026-07-03",
            musicUrl: nil,
            genre: genre,
            vocalGender: vocalGender,
            withLyrics: withLyrics,
            comment: comment,
            musicStatus: .failed
        )
    }

    private static func makeImageData() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }.pngData()!
    }

    private static func dateComponents(_ date: Date?) -> DateComponents? {
        date.map { Calendar.current.dateComponents([.year, .month, .day], from: $0) }
    }

    // 필수 입력 항목을 모두 채운 유효 상태로 설정 (사진은 PNG 원본으로 선택한 상태)
    private func setupValidInput(lyricsOption: LyricsOption = .exclude, vocalGender: VocalGender? = nil) {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        sut.selectedPhotoData = image.pngData()
        sut.selectedPhotoImage = image
        sut.album.travelDestination = "서울"
        sut.album.startDate = Date()
        sut.album.endDate = Date()
        sut.album.lyricsOption = lyricsOption
        sut.album.vocalGender = vocalGender
    }

    // MARK: - isRequiredInputValid

    // 모든 필수 항목 입력 (가사 미포함) -> true
    func test_isRequiredInputValid_whenAllFieldsFilled_exclude_returnsTrue() {
        makeSUT(stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))
        setupValidInput(lyricsOption: .exclude)
        XCTAssertTrue(sut.isRequiredInputValid)
    }

    // 모든 필수 항목 입력 (가사 포함 + vocalGender 있음) -> true
    func test_isRequiredInputValid_whenAllFieldsFilled_includeWithGender_returnsTrue() {
        makeSUT(stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))
        setupValidInput(lyricsOption: .include, vocalGender: .female)
        XCTAssertTrue(sut.isRequiredInputValid)
    }

    // 사진 미선택 -> false
    func test_isRequiredInputValid_whenNoPhoto_returnsFalse() {
        makeSUT(stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))
        setupValidInput()
        sut.selectedPhotoData = nil
        XCTAssertFalse(sut.isRequiredInputValid)
    }

    // 날짜 미선택 -> false
    func test_isRequiredInputValid_whenNoDates_returnsFalse() {
        makeSUT(stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))
        setupValidInput()
        sut.album.startDate = nil
        sut.album.endDate = nil
        XCTAssertFalse(sut.isRequiredInputValid)
    }

    // 가사 포함인데 vocalGender 미선택 -> false
    func test_isRequiredInputValid_whenLyricsIncludeButNoVocalGender_returnsFalse() {
        makeSUT(stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))
        setupValidInput(lyricsOption: .include, vocalGender: nil)
        XCTAssertFalse(sut.isRequiredInputValid)
    }

    // MARK: - submitAlbum: 성공

    // API 성공 -> onSuccess 콜백에 albumId 전달
    func test_submitAlbum_success_callsOnSuccess() async {
        let stub = StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 99))])
        makeSUT(stub: stub)
        setupValidInput()

        let expectation = expectation(description: "onSuccess 호출")
        var receivedAlbumId: Int?

        sut.submitAlbum(
            onStarted: {},
            onSuccess: { albumId in
                receivedAlbumId = albumId
                expectation.fulfill()
            },
            onNetworkError: { _ in XCTFail("onNetworkError가 호출되면 안 됩니다") },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [expectation], timeout: 2.0)
        XCTAssertEqual(receivedAlbumId, 99)
        XCTAssertEqual(stub.callCount, 1)
    }

    // 선택한 사진이 PNG여도 커버는 JPEG로 변환해 전송
    func test_submitAlbum_convertsCoverPhotoToJPEG() async throws {
        let stub = StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 99))])
        makeSUT(stub: stub)
        setupValidInput()

        let expectation = expectation(description: "onSuccess 호출")
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in expectation.fulfill() },
            onNetworkError: { _ in },
            onFatalError: {},
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )
        await fulfillment(of: [expectation], timeout: 2.0)

        let photoData = try XCTUnwrap(stub.lastRequest?.photoData)
        // JPEG 파일 시작 바이트 (SOI 마커)
        XCTAssertEqual(Array(photoData.prefix(2)), [0xFF, 0xD8])
    }

    // MARK: - 음악 생성 횟수

    private func makeQuotaSUT(quota: MusicQuota?, stub: StubAlbumService, analytics: MockAnalyticsService = MockAnalyticsService()) {
        sut = MakeAlbumViewModel(
            albumService: stub,
            quotaService: StubMusicQuotaService(quota: quota),
            analytics: analytics
        )
    }

    // 모두 사용했을 때만 안내 팝업, 무제한이거나 조회에 실패하면 막지 않음
    func test_loadMusicQuota_presentsAlertOnlyWhenExhausted() async {
        let cases: [(quota: MusicQuota?, isAlertPresented: Bool)] = [
            (MusicQuota(dailyLimit: 5, usedCount: 2), false),
            (MusicQuota(dailyLimit: 5, usedCount: 5), true),
            (MusicQuota(dailyLimit: nil, usedCount: 9), false),
            (nil, false)
        ]
        for testCase in cases {
            makeQuotaSUT(quota: testCase.quota, stub: StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 1))]))

            await sut.loadMusicQuota()

            XCTAssertEqual(sut.musicQuota, testCase.quota)
            XCTAssertEqual(sut.isLimitAlertPresented, testCase.isAlertPresented)
        }
    }

    // 생성 요청이 횟수 초과로 거절 -> 횟수 안내만 호출, 실패 이벤트 전송 안 함
    func test_submitAlbum_dailyLimitExceeded_callsOnLimitExceeded() async {
        let analytics = MockAnalyticsService()
        makeQuotaSUT(
            quota: MusicQuota(dailyLimit: 5, usedCount: 4),
            stub: StubAlbumService(results: [.failure(AlbumError.dailyLimitExceeded)]),
            analytics: analytics
        )
        setupValidInput()

        let expectation = expectation(description: "onLimitExceeded 호출")
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in XCTFail("onSuccess가 호출되면 안 됩니다") },
            onNetworkError: { _ in XCTFail("onNetworkError가 호출되면 안 됩니다") },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { expectation.fulfill() }
        )

        await fulfillment(of: [expectation], timeout: 2.0)
        XCTAssertFalse(analytics.loggedEvents.contains { $0.event == .albumCreateFail })
    }

    // MARK: - submitAlbum: 네트워크 오류 (첫 시도)

    // 첫 시도 네트워크 오류 -> onNetworkError 콜백 호출 (재시도 클로저 포함)
    func test_submitAlbum_networkError_firstAttempt_callsOnNetworkError() async {
        let stub = StubAlbumService(results: [.failure(AlbumError.networkError)])
        makeSUT(stub: stub)
        setupValidInput()

        let expectation = expectation(description: "onNetworkError 호출")

        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in XCTFail("onSuccess가 호출되면 안 됩니다") },
            onNetworkError: { _ in expectation.fulfill() },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [expectation], timeout: 2.0)
        XCTAssertEqual(stub.callCount, 1)
    }

    // MARK: - submitAlbum: 네트워크 오류 후 재시도 성공

    // 첫 시도 네트워크 오류 -> 재시도 성공 -> onSuccess 콜백 호출
    func test_submitAlbum_networkError_retrySuccess_callsOnSuccess() async {
        let stub = StubAlbumService(results: [
            .failure(AlbumError.networkError),    // 첫 시도: 실패
            .success(AlbumCreateResponse(albumId: 55))          // 재시도: 성공
        ])
        makeSUT(stub: stub)
        setupValidInput()

        let networkErrorExpectation = expectation(description: "onNetworkError 호출")
        let successExpectation = expectation(description: "onSuccess 호출")
        var receivedAlbumId: Int?

        sut.submitAlbum(
            onStarted: {},
            onSuccess: { albumId in
                receivedAlbumId = albumId
                successExpectation.fulfill()
            },
            onNetworkError: { retryAction in
                networkErrorExpectation.fulfill()
                retryAction()  // 바로 재시도 실행
            },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [networkErrorExpectation, successExpectation], timeout: 2.0)
        XCTAssertEqual(receivedAlbumId, 55)
        XCTAssertEqual(stub.callCount, 2)
    }

    // MARK: - submitAlbum: 재시도도 실패

    // 첫 시도 네트워크 오류 -> 재시도도 네트워크 오류 -> onFatalError 호출
    func test_submitAlbum_networkError_retryAlsoFails_callsOnFatalError() async {
        let stub = StubAlbumService(results: [
            .failure(AlbumError.networkError),    // 첫 시도: 실패
            .failure(AlbumError.networkError)    // 재시도: 실패
        ])
        makeSUT(stub: stub)
        setupValidInput()

        let networkErrorExpectation = expectation(description: "onNetworkError 호출")
        let fatalErrorExpectation = expectation(description: "onFatalError 호출")

        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in XCTFail("onSuccess가 호출되면 안 됩니다") },
            onNetworkError: { retryAction in
                networkErrorExpectation.fulfill()
                retryAction()
            },
            onFatalError: { fatalErrorExpectation.fulfill() },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [networkErrorExpectation, fatalErrorExpectation], timeout: 2.0)
        XCTAssertEqual(stub.callCount, 2)
    }

    // MARK: - submitAlbum: 서버 오류

    // 서버 오류 (재시도 불가) -> 바로 onFatalError 호출
    func test_submitAlbum_serverError_callsOnFatalError() async {
        let stub = StubAlbumService(results: [.failure(AlbumError.serverError)])
        makeSUT(stub: stub)
        setupValidInput()

        let expectation = expectation(description: "onFatalError 호출")

        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in XCTFail("onSuccess가 호출되면 안 됩니다") },
            onNetworkError: { _ in XCTFail("onNetworkError가 호출되면 안 됩니다") },
            onFatalError: { expectation.fulfill() },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [expectation], timeout: 2.0)
        XCTAssertEqual(stub.callCount, 1)
    }

    // MARK: - Analytics

    // 서버 에러로 fatalError 분기 진입 시 album_create_fail이 step=album_request로 기록되는지 검증
    func test_submitAlbum_serverError_logsAlbumCreateFail() async {
        let stub = StubAlbumService(results: [.failure(AlbumError.serverError)])
        let analytics = MockAnalyticsService()
        makeSUT(stub: stub, analytics: analytics)
        setupValidInput()

        let expectation = expectation(description: "onFatalError 호출")
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in },
            onNetworkError: { _ in },
            onFatalError: { expectation.fulfill() },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )
        await fulfillment(of: [expectation], timeout: 2.0)

        XCTAssertEqual(analytics.loggedEvents.count, 1)
        XCTAssertEqual(analytics.loggedEvents.first?.event, .albumCreateFail)
        XCTAssertEqual(
            analytics.loggedEvents.first?.parameters?[.step] as? String,
            AnalyticsStep.albumRequest.rawValue
        )
    }

    // 요청 실패 원인별로 error_type 값이 구분되는지 검증 (네트워크 오류는 재시도까지 실패한 경우)
    func test_submitAlbum_failure_logsErrorTypeByCause() async {
        let cases: [(error: Error, expected: String)] = [
            (AlbumError.networkError, "network_error"),
            (AlbumError.serverError, "server_error"),
            (AlbumError.unauthorized, "unauthorized"),
            (AlbumError.unknown, "unknown")
        ]

        for testCase in cases {
            let analytics = MockAnalyticsService()
            makeSUT(stub: StubAlbumService(results: [.failure(testCase.error)]), analytics: analytics)
            setupValidInput()

            let expectation = expectation(description: "onFatalError 호출: \(testCase.expected)")
            sut.submitAlbum(
                onStarted: {},
                onSuccess: { _ in },
                onNetworkError: { retry in retry() },
                onFatalError: { expectation.fulfill() },
                onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
            )
            await fulfillment(of: [expectation], timeout: 2.0)

            XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
            XCTAssertEqual(analytics.loggedEvents.first?.parameters?[.errorType] as? String, testCase.expected)
        }
    }

    // MARK: - 다시 만들기: 실패한 앨범 정보 채우기

    // 실패한 앨범의 여행지·날짜·가사·보컬·장르·코멘트를 채움 (사진은 커버를 받기 전까지 비어 있음)
    func test_retrySource_prefillsInputs() {
        makeRetrySUT()

        XCTAssertEqual(sut.retryAlbumId, RetryConstants.albumId)
        XCTAssertEqual(sut.album.travelDestination, "제주")
        XCTAssertEqual(Self.dateComponents(sut.album.startDate), DateComponents(year: 2026, month: 7, day: 1))
        XCTAssertEqual(Self.dateComponents(sut.album.endDate), DateComponents(year: 2026, month: 7, day: 3))
        XCTAssertEqual(sut.album.lyricsOption, .include)
        XCTAssertEqual(sut.album.vocalGender, .female)
        XCTAssertEqual(sut.album.selectedGenre, .kPop)
        XCTAssertEqual(sut.album.albumCommentary, "바다를 보며 걷던 날")
        XCTAssertNil(sut.selectedPhotoData)
    }

    // 가사 없는 앨범 -> 보컬 비움, 가사 옵션과 맞지 않는 장르는 미선택
    func test_retrySource_withoutLyrics_clearsVocalAndMismatchedGenre() {
        makeRetrySUT(detail: Self.makeFailedAlbumDetail(withLyrics: false, vocalGender: .male, genre: .kPop))

        XCTAssertEqual(sut.album.lyricsOption, .exclude)
        XCTAssertNil(sut.album.vocalGender)
        XCTAssertNil(sut.album.selectedGenre)
    }

    // 여행지가 입력 제한(25자)보다 길면 잘라서 채움
    func test_retrySource_longRegion_isTruncated() {
        let longRegion = String(repeating: "가", count: 30)
        makeRetrySUT(detail: Self.makeFailedAlbumDetail(region: longRegion))

        XCTAssertEqual(sut.album.travelDestination.count, 25)
    }

    // 이전 커버를 받으면 사진 칸 채움 -> 필수 입력 완료
    func test_loadRetryCoverImage_success_fillsPhoto() async {
        let imageData = Self.makeImageData()
        makeRetrySUT(coverImageLoader: { url in
            XCTAssertEqual(url, RetryConstants.coverUrl)
            return imageData
        })

        await sut.loadRetryCoverImage()

        XCTAssertEqual(sut.selectedPhotoData, imageData)
        XCTAssertNotNil(sut.selectedPhotoImage)
        XCTAssertTrue(sut.isRequiredInputValid)
    }

    // 이전 커버를 받지 못하면 사진 칸만 비워 둠
    func test_loadRetryCoverImage_failure_leavesPhotoEmpty() async {
        makeRetrySUT()

        await sut.loadRetryCoverImage()

        XCTAssertNil(sut.selectedPhotoData)
        XCTAssertNil(sut.selectedPhotoImage)
        XCTAssertEqual(sut.album.travelDestination, "제주")
    }

    // 사용자가 이미 사진을 고른 경우 이전 커버로 덮어쓰지 않음
    func test_loadRetryCoverImage_userPhotoSelected_keepsUserPhoto() async {
        let userPhoto = Self.makeImageData()
        makeRetrySUT(coverImageLoader: { _ in Data([0x00, 0x01]) })
        sut.selectedPhotoData = userPhoto

        await sut.loadRetryCoverImage()

        XCTAssertEqual(sut.selectedPhotoData, userPhoto)
    }

    // MARK: - 다시 만들기: 이전 실패 앨범 정리

    // 다시 만들기 성공 -> 이전 실패 앨범 삭제
    func test_submitAlbum_retrySuccess_deletesPreviousAlbum() async {
        let stub = StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 99))])
        makeRetrySUT(stub: stub)
        setupValidInput()

        let deleted = expectation(description: "이전 앨범 삭제")
        stub.onDeleteAlbum = { deleted.fulfill() }
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in },
            onNetworkError: { _ in XCTFail("onNetworkError가 호출되면 안 됩니다") },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )
        await fulfillment(of: [deleted], timeout: 2.0)

        XCTAssertEqual(stub.deletedAlbumIds, [String(RetryConstants.albumId)])
        XCTAssertNil(sut.retryAlbumId)
    }

    // 이전 앨범 삭제 실패 -> 생성 성공 흐름에 영향 없음
    func test_submitAlbum_retrySuccess_deleteFails_stillSucceeds() async {
        let stub = StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 99))])
        stub.deleteError = AlbumError.serverError
        makeRetrySUT(stub: stub)
        setupValidInput()

        let succeeded = expectation(description: "onSuccess 호출")
        let deleted = expectation(description: "이전 앨범 삭제 시도")
        stub.onDeleteAlbum = { deleted.fulfill() }
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in succeeded.fulfill() },
            onNetworkError: { _ in XCTFail("onNetworkError가 호출되면 안 됩니다") },
            onFatalError: { XCTFail("onFatalError가 호출되면 안 됩니다") },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )

        await fulfillment(of: [succeeded, deleted], timeout: 2.0)
    }

    // 다시 만들기 실패 -> 이전 실패 앨범 유지 (다시 시도 가능)
    func test_submitAlbum_retryFails_keepsPreviousAlbum() async {
        let stub = StubAlbumService(results: [.failure(AlbumError.serverError)])
        makeRetrySUT(stub: stub)
        setupValidInput()

        let failed = expectation(description: "onFatalError 호출")
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in XCTFail("onSuccess가 호출되면 안 됩니다") },
            onNetworkError: { _ in },
            onFatalError: { failed.fulfill() },
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )
        await fulfillment(of: [failed], timeout: 2.0)

        XCTAssertTrue(stub.deletedAlbumIds.isEmpty)
        XCTAssertEqual(sut.retryAlbumId, RetryConstants.albumId)
    }

    // 일반 앨범 만들기 성공 -> 삭제 요청 없음
    func test_submitAlbum_withoutRetry_doesNotDeleteAlbum() async {
        let stub = StubAlbumService(results: [.success(AlbumCreateResponse(albumId: 99))])
        makeSUT(stub: stub)
        setupValidInput()

        let succeeded = expectation(description: "onSuccess 호출")
        sut.submitAlbum(
            onStarted: {},
            onSuccess: { _ in succeeded.fulfill() },
            onNetworkError: { _ in },
            onFatalError: {},
            onLimitExceeded: { XCTFail("onLimitExceeded가 호출되면 안 됩니다") }
        )
        await fulfillment(of: [succeeded], timeout: 2.0)
        await Task.yield()

        XCTAssertTrue(stub.deletedAlbumIds.isEmpty)
    }
}
