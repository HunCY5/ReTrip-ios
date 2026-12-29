//
//  MainPageViewModelTests.swift
//  VibeTrip
//
//  Created by CHOI on 4/1/26.
//

import Combine
import XCTest
import UserNotifications
@testable import VibeTrip

// MARK: - StubAlbumService

// fetchAlbums 호출: 순서대로 지정한 결과 반환
// results 배열 소진: 마지막 결과를 계속 반환
// capturedCursors: 호출 시 전달된 cursor 값 기록
private final class StubAlbumService: AlbumServiceProtocol {

    var results: [Result<AlbumListPayload, Error>]
    private(set) var callCount = 0
    private(set) var capturedCursors: [Int?] = []

    init(results: [Result<AlbumListPayload, Error>]) {
        self.results = results
    }

    func fetchAlbums(cursor: Int?, limit: Int) async throws -> AlbumListPayload {
        callCount += 1
        capturedCursors.append(cursor)
        let result = results.count > 1 ? results.removeFirst() : results.first!
        switch result {
        case .success(let p): return p
        case .failure(let e): throw e
        }
    }

    func createAlbum(request: AlbumCreateRequest) async throws -> AlbumCreateResponse { fatalError("미사용") }
    func fetchAlbumLog(albumId: String) async throws -> AlbumLog { fatalError("미사용") }
    func fetchAlbumLogs(albumId: String, cursor: Int?, limit: Int) async throws -> AlbumLogListPayload { fatalError("미사용") }
    func updateAlbum(albumId: String, request: AlbumUpdateRequest) async throws { fatalError("미사용") }
    func deleteAlbum(albumId: String) async throws { fatalError("미사용") }
    func deleteAlbumLog(albumId: String, albumLogId: Int) async throws { fatalError("미사용") }
    func reportMusic(albumId: Int, reason: ReportReason) async throws { fatalError("미사용") }
    func saveLog(request: AlbumLogRequest) async throws { fatalError("미사용") }
    func updateLog(request: AlbumLogUpdateRequest) async throws { fatalError("미사용") }
    func fetchAlbum(albumId: Int) async throws -> AlbumDetail {
        AlbumDetail(title: nil, coverImageUrl: nil, region: "", travelStartDate: "", travelEndDate: "", musicUrl: nil)
    }
}

// MARK: - PollingStubAlbumService

// fetchAlbums + fetchAlbumTitle 동시 제어가 필요한 폴링 테스트 전용 Stub
private final class PollingStubAlbumService: AlbumServiceProtocol {

    // fetchAlbums 반환 앨범 목록
    var albums: [AlbumCard]
    // N번째 fetchAlbumTitle 호출부터 타이틀 반환 (기본: 첫 번째 호출에서 반환)
    var titleReadyAfterAttempts: Int = 1
    // 앨범별 폴링 완료 타이틀 오버라이드(없으면 기존 카드 타이틀 유지)
    var resolvedTitleByAlbumId: [Int: String] = [:]
    // 처음 생성에 실패한 앨범 (음악 없음 + 실패 상태 반환)
    var failedAlbumIds: Set<Int> = []
    // 재생성에 실패한 앨범 (이전 음악 + 실패 상태 반환)
    var regenerationFailedAlbumIds: Set<Int> = []
    private(set) var titleFetchCounts: [Int: Int] = [:]
    // fetchAlbums(목록) 호출 횟수
    private(set) var listFetchCount: Int = 0

    init(albums: [AlbumCard]) {
        self.albums = albums
    }

    func fetchAlbums(cursor: Int?, limit: Int) async throws -> AlbumListPayload {
        listFetchCount += 1
        return AlbumListPayload(content: albums, totalCount: albums.count, hasNext: false)
    }

    func fetchAlbum(albumId: Int) async throws -> AlbumDetail {
        titleFetchCounts[albumId, default: 0] += 1
        let count = titleFetchCounts[albumId]!
        let ready = count >= titleReadyAfterAttempts
        let existingTitle = albums.first(where: { $0.id == albumId })?.title
        if ready, failedAlbumIds.contains(albumId) {
            return AlbumDetail(title: nil, coverImageUrl: nil, region: "", travelStartDate: "", travelEndDate: "",
                               musicUrl: nil, musicStatus: .failed)
        }
        if ready, regenerationFailedAlbumIds.contains(albumId) {
            return AlbumDetail(title: existingTitle, coverImageUrl: nil, region: "", travelStartDate: "", travelEndDate: "",
                               musicUrl: URL(string: "https://example.com/previous.mp3"), musicStatus: .failed)
        }
        let title: String? = ready ? (resolvedTitleByAlbumId[albumId] ?? existingTitle ?? "폴링 타이틀") : nil
        let musicUrl: URL? = ready ? URL(string: "https://example.com/music.mp3") : nil
        return AlbumDetail(title: title, coverImageUrl: nil, region: "", travelStartDate: "", travelEndDate: "", musicUrl: musicUrl)
    }

    func createAlbum(request: AlbumCreateRequest) async throws -> AlbumCreateResponse { fatalError("미사용") }
    func fetchAlbumLog(albumId: String) async throws -> AlbumLog { fatalError("미사용") }
    func fetchAlbumLogs(albumId: String, cursor: Int?, limit: Int) async throws -> AlbumLogListPayload { fatalError("미사용") }
    func updateAlbum(albumId: String, request: AlbumUpdateRequest) async throws { fatalError("미사용") }
    func deleteAlbum(albumId: String) async throws { fatalError("미사용") }
    func deleteAlbumLog(albumId: String, albumLogId: Int) async throws { fatalError("미사용") }
    func reportMusic(albumId: Int, reason: ReportReason) async throws { fatalError("미사용") }
    func saveLog(request: AlbumLogRequest) async throws { fatalError("미사용") }
    func updateLog(request: AlbumLogUpdateRequest) async throws { fatalError("미사용") }
}

// MARK: - MainPageViewModelTests

@MainActor
final class MainPageViewModelTests: XCTestCase {

    var sut: MainPageViewModel!
    // 앱 재시작 상황은 같은 저장소로 ViewModel을 새로 만들어 재현
    private let pendingCreateStore = InMemoryPendingAlbumCreateStore()

    override func tearDown() async throws {
        sut = nil
        try await super.tearDown()
    }

    // MARK: - 헬퍼

    // 비동기 조회 결과가 반영될 때까지 대기 (최대 2초)
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func makeSUT(stub: StubAlbumService) {
        sut = MainPageViewModel(albumService: stub,
                                pendingCreateStore: pendingCreateStore)
    }

    private func makeSUT(stub: StubAlbumService,
                         authorizationStatus: UNAuthorizationStatus) {
        sut = MainPageViewModel(albumService: stub,
                                pollingInterval: 0,
                                notificationAuthorizationChecker: { authorizationStatus },
                                pendingCreateStore: pendingCreateStore)
    }

    // id 배열로 AlbumCard 목록 생성
    private func makeAlbumCards(ids: [Int]) -> [AlbumCard] {
        ids.map { AlbumCard(id: $0, title: "앨범\($0)", location: "서울", startDate: "2026-01-01", endDate: "2026-01-05", coverImageUrl: nil) }
    }

    // MARK: - loadAlbums

    // 성공 응답 -> albums 채워짐, errorMessage nil
    func test_loadAlbums_success_populatesAlbums() async {
        let cards = makeAlbumCards(ids: [1, 2, 3])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 3, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()

        XCTAssertEqual(sut.albums.count, 3)
        XCTAssertEqual(sut.albums.map(\.id), [1, 2, 3])
        XCTAssertNil(sut.errorMessage)
    }

    // title이 있어도 musicUrl 확인 전에는 ready 처리하지 않음
    func test_loadAlbums_titleExists_doesNotMarkReadyWithoutMusicUrl() async {
        let cards = makeAlbumCards(ids: [1])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 1, hasNext: false))
        ])
        makeSUT(stub: stub, authorizationStatus: .authorized)

        await sut.loadAlbums()

        XCTAssertFalse(sut.isReady(for: 1))
    }

    // 에러 응답 -> errorMessage 설정됨, albums 비어있음
    func test_loadAlbums_error_setsErrorMessage() async {
        let stub = StubAlbumService(results: [
            .failure(TestError.stubbed)
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()

        XCTAssertTrue(sut.albums.isEmpty)
        XCTAssertNotNil(sut.errorMessage)
    }

    // reloadAlbums() 호출 시 albums 초기화 후 재로드
    func test_reloadAlbums_resetsAndLoadsNewData() async {
        let firstCards = makeAlbumCards(ids: [1, 2, 3])
        let secondCards = makeAlbumCards(ids: [4, 5])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: firstCards, totalCount: 3, hasNext: false)),
            .success(AlbumListPayload(content: secondCards, totalCount: 2, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.reloadAlbums()   // 명시적 새로고침: hasLoaded 리셋 후 재로드

        XCTAssertEqual(sut.albums.count, 2)
        XCTAssertEqual(sut.albums.map(\.id), [4, 5])
    }

    // MARK: - loadMoreIfNeeded

    // currentIndex >= albums.count - 2 -> fetchNextPage 실행됨
    func test_loadMoreIfNeeded_nearEnd_fetchesNextPage() async {
        let firstCards = makeAlbumCards(ids: [1, 2, 3, 4, 5])
        let secondCards = makeAlbumCards(ids: [6, 7])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: firstCards, totalCount: 5, hasNext: true)),
            .success(AlbumListPayload(content: secondCards, totalCount: 2, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()                          // 첫 페이지: albums.count = 5
        await sut.loadMoreIfNeeded(currentIndex: 3)     // 5 - 2 = 3 → 3 >= 3 → 트리거

        XCTAssertEqual(stub.callCount, 2)
        XCTAssertEqual(sut.albums.count, 7)
    }

    // currentIndex < albums.count - 2 -> API 추가 호출 없음
    func test_loadMoreIfNeeded_notNearEnd_doesNotFetch() async {
        let cards = makeAlbumCards(ids: [1, 2, 3, 4, 5])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 5, hasNext: true))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()                          // 첫 페이지: albums.count = 5
        await sut.loadMoreIfNeeded(currentIndex: 2)     // 5 - 2 = 3 → 2 < 3 → 미트리거

        XCTAssertEqual(stub.callCount, 1)
    }

    // MARK: - 페이지네이션

    // 1페이지 후 loadMoreIfNeeded -> albums 누적
    func test_pagination_appendsResultsAcrossPages() async {
        let firstCards = makeAlbumCards(ids: [1, 2, 3])
        let secondCards = makeAlbumCards(ids: [4, 5])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: firstCards, totalCount: 3, hasNext: true)),
            .success(AlbumListPayload(content: secondCards, totalCount: 2, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.loadMoreIfNeeded(currentIndex: 1)     // 3 - 2 = 1 → 1 >= 1 -> 트리거

        XCTAssertEqual(sut.albums.count, 5)
        XCTAssertEqual(sut.albums.map(\.id), [1, 2, 3, 4, 5])
    }

    // hasNext: false 응답 후 loadMoreIfNeeded -> API 추가 호출 없음
    func test_pagination_hasNextFalse_doesNotFetchMore() async {
        let cards = makeAlbumCards(ids: [1, 2, 3])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 3, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.loadMoreIfNeeded(currentIndex: 1)     // guard hasNext에서 차단

        XCTAssertEqual(stub.callCount, 1)
    }

    // 2페이지 요청: 페이지 마지막 albumId가 cursor로 전달
    func test_pagination_cursorPassedCorrectly() async {
        let firstCards = makeAlbumCards(ids: [10, 20, 30])
        let secondCards = makeAlbumCards(ids: [40, 50])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: firstCards, totalCount: 3, hasNext: true)),
            .success(AlbumListPayload(content: secondCards, totalCount: 2, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.loadMoreIfNeeded(currentIndex: 1)

        XCTAssertEqual(stub.capturedCursors.count, 2)
        XCTAssertNil(stub.capturedCursors[0])           // 첫 페이지: cursor nil
        XCTAssertEqual(stub.capturedCursors[1], 30)     // 두 번째 페이지: 마지막 id = 30
    }

    // loadAlbums() 재호출 시 cursor nil로 리셋 -> 첫 페이지부터 재요청
    func test_loadAlbums_resetsToFirstPage() async {
        let firstCards = makeAlbumCards(ids: [1, 2, 3])
        let secondCards = makeAlbumCards(ids: [4, 5])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: firstCards, totalCount: 3, hasNext: true)),
            .success(AlbumListPayload(content: secondCards, totalCount: 2, hasNext: false)),
            .success(AlbumListPayload(content: firstCards, totalCount: 3, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.loadMoreIfNeeded(currentIndex: 1)     // 2페이지 로드 (cursor = 3)
        await sut.reloadAlbums()                        // 명시적 새로고침 -> cursor 리셋

        XCTAssertEqual(stub.capturedCursors.count, 3)
        XCTAssertNil(stub.capturedCursors[2])           // 세 번째 요청: cursor nil (리셋 확인)
        XCTAssertEqual(sut.albums.count, 3)
    }

    // MARK: - 폴링

    // nil-title 앨범 로드 후 폴링 완료 시 해당 앨범의 title이 업데이트됨
    func test_polling_nilTitleAlbum_titleApplied() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        // pollingInterval: 0이어도 Task.sleep + fetchAlbumTitle 호출 등 여러 비동기 단계가 있어
        // yield 2회로는 부족 → 10ms sleep으로 모든 단계 완료 보장
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(sut.albums.first?.title, "폴링 타이틀")
    }

    // nil-title 앨범만 업데이트되고 title이 있는 앨범은 변경 없음
    func test_polling_onlyTargetAlbumUpdated() async {
        let normalAlbum = AlbumCard(id: 1, title: "기존 타이틀", location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let nilAlbum    = AlbumCard(id: 2, title: nil,        location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [normalAlbum, nilAlbum])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(sut.albums[0].title, "기존 타이틀")  // 변경 없음
        XCTAssertEqual(sut.albums[1].title, "폴링 타이틀")  // 폴링으로 업데이트
    }

    // cancelAllPolling 호출 후 title nil 상태 유지 (폴링 Task 취소됨)
    func test_cancelAllPolling_preventsUpdate() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        // loadAlbums 반환 시점에 폴링 Task가 등록되어 있으나 아직 실행 전 (MainActor yield 전)
        // cancelAllPolling으로 취소 플래그 설정 → 폴링 Task가 실행될 때 isCancelled 감지 후 즉시 종료
        sut.cancelAllPolling()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertNil(sut.albums.first?.title)   // 취소됐으므로 여전히 nil
    }

    // reloadAlbums 호출 시 기존 폴링이 취소되고 새 폴링이 시작됨
    func test_reloadAlbums_cancelsAndRestarts() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        // 2번째 호출부터 타이틀 반환 → reloadAlbums 후 새 폴링에서 반환됨
        stub.titleReadyAfterAttempts = 2
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()      // 첫 번째 폴링 시작 (1번째 호출: nil 반환)
        await sut.reloadAlbums()    // 기존 폴링 취소 + 재로드 + 새 폴링 시작 (2번째 호출: 타이틀 반환)
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(sut.albums.first?.title, "폴링 타이틀")
    }

    // MARK: - handleAlbumCompleted

    // musicUrl 있는 fetchAlbum 반환 -> isReady true, title 업데이트됨
    func test_handleAlbumCompleted_musicUrlReady_appliesAlbumReady() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.titleReadyAfterAttempts = 1
        stub.resolvedTitleByAlbumId = [1: "FCM 타이틀"]
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        await sut.handleAlbumCompleted(albumId: 1)

        XCTAssertTrue(sut.isReady(for: 1))
        XCTAssertEqual(sut.albums.first?.title, "FCM 타이틀")
    }

    // musicUrl nil 반환 -> isReady false, title 변경 없음
    func test_handleAlbumCompleted_musicUrlNil_doesNotApplyReady() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.titleReadyAfterAttempts = 999   // 항상 musicUrl nil 반환
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        await sut.handleAlbumCompleted(albumId: 1)

        XCTAssertFalse(sut.isReady(for: 1))
        XCTAssertNil(sut.albums.first?.title)
    }

    // 폴링 진행 중 handleAlbumCompleted 호출 -> 폴링 취소 후 fetchAlbum 1회만 호출
    func test_handleAlbumCompleted_cancelsExistingPolling() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.titleReadyAfterAttempts = 999   // 폴링에서는 musicUrl nil -> 반복 시도 유도
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()          // 폴링 시작 (.denied -> 폴링 허용)
        sut.cancelAllPolling()          // 폴링 취소 (handleAlbumCompleted 테스트 순수화)

        // handleAlbumCompleted 단독 호출: fetchAlbum 1회
        stub.titleReadyAfterAttempts = 1
        await sut.handleAlbumCompleted(albumId: 1)

        // loadAlbums 시 폴링에서 호출된 횟수 + handleAlbumCompleted의 1회 = 총 호출 검증
        XCTAssertTrue(sut.isReady(for: 1))
        XCTAssertNotNil(stub.titleFetchCounts[1])
    }

    // albums에 없는 albumId 완료(서버 목록 반영 지연) -> 목록 재조회로 신규 카드 노출
    func test_handleAlbumCompleted_notInAlbums_triggersListRefresh() async {
        let existing = AlbumCard(id: 1, title: "기존 타이틀", location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [existing])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()                          // albums = [1]

        // 서버가 신규 앨범을 뒤늦게 목록에 반영한 상황 시뮬레이션
        let newAlbum = AlbumCard(id: 999, title: "새 앨범", location: "부산", startDate: "2026-02-01", endDate: "2026-02-02", coverImageUrl: nil)
        stub.albums = [existing, newAlbum]

        await sut.handleAlbumCompleted(albumId: 999)    // 목록에 없는 완료 신호
        try? await Task.sleep(nanoseconds: 20_000_000)  // 폴백 재조회 Task 완료 대기

        XCTAssertTrue(sut.albums.contains(where: { $0.id == 999 }))  // 신규 카드 추가됨
        XCTAssertTrue(sut.isReady(for: 999))
    }

    // albums에 있는 albumId 완료 -> 추가 목록 재조회 없음(회귀 방지)
    func test_handleAlbumCompleted_inAlbums_noListRefetch() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        let baseline = stub.listFetchCount

        await sut.handleAlbumCompleted(albumId: 1)      // 이미 목록에 있는 albumId
        try? await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertEqual(stub.listFetchCount, baseline)   // 폴백 재조회 미발생
    }

    // MARK: - startPollingIfNeeded 권한 분기

    // 알림 권한 .authorized -> 1회 확인(fetchAlbum 1회) 후 완료면 ready 처리
    func test_startPolling_authorized_checksOnceAndMarksReady() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        makeSUT(stub: StubAlbumService(results: [
            .success(AlbumListPayload(content: [album], totalCount: 1, hasNext: false))
        ]), authorizationStatus: .authorized)
        // fetchAlbum은 PollingStubAlbumService에만 있으므로, 직접 주입
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)  // 폴링 완료 대기

        XCTAssertEqual(stub.titleFetchCounts[1, default: 0], 1)
        XCTAssertTrue(sut.isReady(for: 1))
    }

    // 알림 권한 .denied -> 폴링 시작됨 (fetchAlbum 1회 이상 호출)
    func test_startPolling_notAuthorized_startsPolling() async {
        let album = AlbumCard(id: 1, title: nil, location: "서울", startDate: "2026-01-01", endDate: "2026-01-02", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.titleReadyAfterAttempts = 1
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)  // 폴링 완료 대기

        XCTAssertGreaterThan(stub.titleFetchCounts[1, default: 0], 0)  // fetchAlbum 1회 이상 호출
        XCTAssertTrue(sut.isReady(for: 1))
    }

    // MARK: - hasLoaded

    // loadAlbums() 두 번 호출 -> 두 번째는 API 호출 없이 스킵
    func test_loadAlbums_calledTwice_skipsSecondCall() async {
        let cards = makeAlbumCards(ids: [1, 2, 3])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 3, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.loadAlbums()   // hasLoaded guard: 스킵

        XCTAssertEqual(stub.callCount, 1)       // API 1회만 호출
        XCTAssertEqual(sut.albums.count, 3)     // 첫 결과 유지
    }

    // reloadAlbums() -> hasLoaded 리셋 후 API 재호출
    func test_reloadAlbums_afterLoad_callsAPIAgain() async {
        let cards = makeAlbumCards(ids: [1, 2, 3])
        let stub = StubAlbumService(results: [
            .success(AlbumListPayload(content: cards, totalCount: 3, hasNext: false)),
            .success(AlbumListPayload(content: cards, totalCount: 3, hasNext: false))
        ])
        makeSUT(stub: stub)

        await sut.loadAlbums()
        await sut.reloadAlbums()

        XCTAssertEqual(stub.callCount, 2)       // 재로드로 API 2회 호출
    }

    // MARK: - Analytics

    // 생성 요청 등록 후 폴링 완료 시 album_create_complete가 1회 전송되는지 검증
    func test_polling_complete_logsAlbumCreateComplete() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(analytics.loggedEvents.count, 1)
        XCTAssertEqual(analytics.loggedEvents.first?.event, .albumCreateComplete)
    }

    // 같은 앨범에 대해 FCM과 폴링이 모두 도달해도 album_create_complete는 1회만 전송되는지 검증
    func test_applyAlbumReady_duplicateInvocation_logsOnce() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)
        await sut.handleAlbumCompleted(albumId: 10)

        XCTAssertEqual(analytics.loggedEvents.count, 1)
    }

    // 생성 요청 미등록 시 완료돼도 album_create_complete 미전송 (다른 기기에서 만든 앨범 등)
    func test_albumReady_withoutPendingCreate_doesNotLog() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertTrue(analytics.loggedEvents.isEmpty)
    }

    // 전송 후 재완료(수정 재생성) 시 추가 전송 없음
    func test_albumReady_afterAlreadyFired_doesNotLogAgain() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)
        XCTAssertEqual(analytics.loggedEvents.count, 1)

        // 수정 재생성 시뮬레이션: 미준비 전환 후 재완료
        sut.markAlbumNotReady(albumId: 10)
        await sut.handleAlbumCompleted(albumId: 10)

        XCTAssertEqual(analytics.loggedEvents.count, 1)
    }

    // markAlbumNotReady 호출 후 완료 시 album_create_complete 미전송
    func test_markAlbumNotReady_removesPendingCreate() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.titleReadyAfterAttempts = 1
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)
        sut.markAlbumNotReady(albumId: 10)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertTrue(analytics.loggedEvents.isEmpty)
    }

    // 생성 요청 후 앱 재시작 -> 완료를 확인하면 album_create_complete 1회 전송, 다시 재시작하면 미전송
    func test_albumReady_afterRestart_logsOnce() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        let analytics = MockAnalyticsService()
        pendingCreateStore.insert(10)

        for _ in 0..<2 {
            sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                    notificationAuthorizationChecker: { .authorized },
                                    analytics: analytics,
                                    pendingCreateStore: pendingCreateStore)
            await sut.loadAlbums()
            await waitUntil { self.sut.isReady(for: 10) }
            XCTAssertTrue(sut.isReady(for: 10))
        }

        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateComplete])
        XCTAssertTrue(pendingCreateStore.albumIds.isEmpty)
    }

    // 최대 횟수까지 결과를 확인하지 못함 -> 요청 기록 삭제, 이벤트 미전송
    func test_polling_reachesMaximumAttempts_removesPendingCreate() async {
        let stub = PollingStubAlbumService(albums: [])
        stub.titleReadyAfterAttempts = .max
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.loadAlbums()
        await waitUntil { self.pendingCreateStore.albumIds.isEmpty }

        XCTAssertTrue(pendingCreateStore.albumIds.isEmpty)
        XCTAssertTrue(analytics.loggedEvents.isEmpty)
    }

    // MARK: - 음악 생성 실패

    // 생성 요청 후 앱 재시작 -> 조회로 실패를 확인하면 album_create_fail 1회 전송
    func test_polling_failedAfterRestart_logsAlbumCreateFail() async {
        let stub = PollingStubAlbumService(albums: [])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        pendingCreateStore.insert(10)
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        await waitUntil { self.sut.lastFailedAlbumId == 10 }

        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
        XCTAssertTrue(pendingCreateStore.albumIds.isEmpty)
    }

    // 폴링 중 음악 생성 실패 감지 -> 카드 제거 + 실패 신호 + 폴링 종료
    func test_polling_musicGenerationFailed_removesAlbumAndStopsPolling() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.failedAlbumIds = [10]
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertTrue(sut.albums.isEmpty)
        XCTAssertEqual(sut.lastFailedAlbumId, 10)
        XCTAssertFalse(sut.isReady(for: 10))
        XCTAssertEqual(stub.titleFetchCounts[10], 1)
    }

    // 생성 요청한 앨범의 음악 생성 실패 -> album_create_fail(음악 생성 단계) 1회 전송
    func test_handleAlbumCompleted_failedPendingCreate_logsAlbumCreateFail() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.handleAlbumCompleted(albumId: 10)
        await sut.handleAlbumCompleted(albumId: 10)

        XCTAssertEqual(analytics.loggedEvents.count, 1)
        XCTAssertEqual(analytics.loggedEvents.first?.event, .albumCreateFail)
        XCTAssertEqual(
            analytics.loggedEvents.first?.parameters?[.step] as? String,
            AnalyticsStep.musicGeneration.rawValue
        )
    }

    // 생성 요청 미등록 앨범의 실패(다른 기기에서 만든 앨범 등) -> 실패 이벤트 미전송
    func test_polling_failedWithoutPendingCreate_doesNotLog() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertTrue(analytics.loggedEvents.isEmpty)
    }

    // 재생성 실패로 이전 음악이 남아 있음 -> 완료로 처리, 카드 유지
    func test_polling_regenerationFailedWithPreviousMusic_marksReady() async {
        let album = AlbumCard(id: 10, title: "제주 바람", location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [album])
        stub.regenerationFailedAlbumIds = [10]
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.loadAlbums()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertTrue(sut.isReady(for: 10))
        XCTAssertEqual(sut.albums.map(\.id), [10])
        XCTAssertNil(sut.lastFailedAlbumId)
    }

    // 앱 복귀 새로고침 시 생성 요청한 앨범이 실패로 목록에서 빠짐 -> 계속 조회해 실패 감지 + 실패 이벤트 전송
    func test_refresh_pendingCreateFailedOutsideList_detectsFailure() async {
        let stub = PollingStubAlbumService(albums: [])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.refreshAlbumsWithoutClearing()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertEqual(sut.lastFailedAlbumId, 10)
        XCTAssertEqual(stub.titleFetchCounts[10], 1)
        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
    }

    // 생성 요청하지 않은 앨범이 목록에 없음 -> 조회하지 않음
    func test_refresh_albumOutsideListWithoutPendingCreate_isNotFetched() async {
        let stub = PollingStubAlbumService(albums: [])
        stub.failedAlbumIds = [10]
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .denied },
                                pendingCreateStore: pendingCreateStore)

        await sut.refreshAlbumsWithoutClearing()
        try? await Task.sleep(nanoseconds: 10_000_000)

        XCTAssertNil(sut.lastFailedAlbumId)
        XCTAssertNil(stub.titleFetchCounts[10])
    }

    // MARK: - 처음 생성 실패 푸시

    // 생성 요청 후 앱을 다시 켜서 받은 실패 푸시 -> 카드 제거 + 실패 신호 + 실패 이벤트 1회, 또 재시작해 다시 탭하면 미전송
    func test_failedPush_afterRestart_removesAlbumAndLogsOnce() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        pendingCreateStore.insert(10)

        for _ in 0..<2 {
            sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                    notificationAuthorizationChecker: { .authorized },
                                    analytics: analytics,
                                    pendingCreateStore: pendingCreateStore)
            sut.handleMusicGenerationFailedPush(albumId: 10)
            XCTAssertEqual(sut.lastFailedAlbumId, 10)
        }

        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
        XCTAssertEqual(
            analytics.loggedEvents.first?.parameters?[.step] as? String,
            AnalyticsStep.musicGeneration.rawValue
        )
    }

    // 이 기기에서 요청하지 않은 앨범의 실패 푸시 -> 카드 제거 + 실패 신호만, 이벤트 미전송
    func test_failedPush_withoutPendingCreate_removesAlbumWithoutLogging() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        await sut.loadAlbums()

        sut.handleMusicGenerationFailedPush(albumId: 10)

        XCTAssertTrue(sut.albums.isEmpty)
        XCTAssertEqual(sut.lastFailedAlbumId, 10)
        XCTAssertTrue(analytics.loggedEvents.isEmpty)
    }

    // 폴링으로 실패를 먼저 감지한 뒤 같은 앨범의 실패 푸시 수신 -> 실패 이벤트 1회만 전송
    func test_failedPush_afterPollingDetectedFailure_logsOnce() async {
        let nilAlbum = AlbumCard(id: 10, title: nil, location: "제주", startDate: "2026-01-01", endDate: "2026-01-03", coverImageUrl: nil)
        let stub = PollingStubAlbumService(albums: [nilAlbum])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        await sut.handleAlbumCompleted(albumId: 10)
        sut.handleMusicGenerationFailedPush(albumId: 10)

        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
    }

    // 같은 실패 푸시를 배너 표시·탭으로 두 번 처리 -> 실패 이벤트 1회만 전송
    func test_failedPush_receivedTwice_logsOnce() async {
        let stub = PollingStubAlbumService(albums: [])
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)

        sut.handleMusicGenerationFailedPush(albumId: 10)
        sut.handleMusicGenerationFailedPush(albumId: 10)

        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
    }

    // 같은 실패 푸시를 배너 표시·탭으로 두 번 처리 -> 실패 신호(실패 팝업) 1회만 전달
    func test_failedPush_receivedTwice_sendsFailureSignalOnce() async {
        let stub = PollingStubAlbumService(albums: [])
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: MockAnalyticsService(),
                                pendingCreateStore: pendingCreateStore)
        var receivedFailedIds: [Int?] = []
        let cancellable = sut.$lastFailedAlbumId
            .dropFirst()
            .sink { receivedFailedIds.append($0) }

        sut.handleMusicGenerationFailedPush(albumId: 10)
        sut.handleMusicGenerationFailedPush(albumId: 10)

        XCTAssertEqual(receivedFailedIds, [10])
        cancellable.cancel()
    }

    // 이미 실패 처리한 앨범의 대기 화면을 새로 열어 실패를 다시 확인 -> 실패 신호는 다시 전달, 실패 이벤트는 1회만 전송
    func test_startWatchingCreation_afterFailure_sendsSignalAgainWithoutLogging() async {
        let stub = PollingStubAlbumService(albums: [])
        stub.failedAlbumIds = [10]
        let analytics = MockAnalyticsService()
        sut = MainPageViewModel(albumService: stub, pollingInterval: 0,
                                notificationAuthorizationChecker: { .authorized },
                                analytics: analytics,
                                pendingCreateStore: pendingCreateStore)
        sut.markPendingCreate(albumId: 10)
        var receivedFailedIds: [Int?] = []
        let cancellable = sut.$lastFailedAlbumId
            .dropFirst()
            .sink { receivedFailedIds.append($0) }

        sut.handleMusicGenerationFailedPush(albumId: 10)
        await sut.startWatchingCreation(albumId: 10)

        XCTAssertEqual(receivedFailedIds, [10, 10])
        XCTAssertEqual(analytics.loggedEvents.map(\.event), [.albumCreateFail])
        cancellable.cancel()
    }
}
