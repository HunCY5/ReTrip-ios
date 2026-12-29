//
//  NotificationFlowTests.swift
//  VibeTripTests
//
//  Created by CHOI on 4/9/26.
//

import XCTest
@testable import VibeTrip

private final class StubAlarmServiceForNotificationFlow: AlarmServiceProtocol {
    var fetchResult: Result<[AlarmResponse], Error> = .success([])

    func fetchAlarms() async throws -> [AlarmResponse] {
        switch fetchResult {
        case .success(let responses): return responses
        case .failure(let error): throw error
        }
    }

    func deleteAlarm(alarmId: Int) async throws {}
}

@MainActor
final class NotificationFlowTests: XCTestCase {

    // MARK: - FCM -> Navigation

    // CREATING 푸시 payload는 생성 대기 화면 액션으로 매핑
    func test_fcmCreating_mapsToOpenAlbumCreationLoading() {
        let payload = FCMPayload(
            type: "CREATING",
            data: FCMPayloadData(albumId: 11, taskId: "task-1", isRegeneration: nil),
            error: nil
        )

        XCTAssertEqual(payload.toNavigationAction(), .openAlbumCreationLoading(albumId: "11"))
    }

    // COMPLETED 푸시 payload는 해당 albumId 상세 화면 액션으로 매핑
    func test_fcmCompleted_mapsToOpenAlbumDetail() {
        let payload = FCMPayload(
            type: "COMPLETED",
            data: FCMPayloadData(albumId: 33, taskId: "task-2", isRegeneration: nil),
            error: nil
        )

        XCTAssertEqual(payload.toNavigationAction(), .openAlbumDetail(albumId: "33"))
    }

    // FAILED 푸시 payload(기존 error.data 형식)는 실패한 앨범 이동 액션으로 매핑
    func test_fcmFailed_legacyErrorData_mapsToOpenFailedAlbum() {
        let payload = FCMPayload(
            type: "FAILED",
            data: nil,
            error: FCMPayloadError(
                errorCode: "ALBUM_CREATE_FAILED",
                message: "생성 실패",
                data: FCMPayloadErrorData(albumId: 44)
            )
        )

        XCTAssertEqual(payload.toNavigationAction(), .openFailedAlbum(albumId: "44"))
        XCTAssertTrue(payload.isFirstCreationFailure)
    }

    // Supabase 실패 푸시(JSON 문자열 payload) -> 앨범 식별자·재생성 여부 해석
    func test_fcmFailed_supabasePayload_decodesAlbumAndRegenerationFlag() throws {
        let userInfo: [AnyHashable: Any] = [
            "payload": #"{"type":"FAILED","data":{"albumId":55,"isRegeneration":true}}"#
        ]

        let payload = try XCTUnwrap(FCMPayload.decode(from: userInfo))

        XCTAssertEqual(payload.failedAlbumId, 55)
        XCTAssertFalse(payload.isFirstCreationFailure)
        XCTAssertEqual(payload.toNavigationAction(), .openFailedAlbum(albumId: "55"))
    }

    // 처음 생성 실패 푸시 -> 처음 생성 실패로 판단 (재생성 여부가 없으면 처음 생성으로 취급)
    func test_fcmFailed_firstCreation_isFirstCreationFailure() {
        let explicit = FCMPayload(
            type: "FAILED",
            data: FCMPayloadData(albumId: 56, taskId: nil, isRegeneration: false),
            error: nil
        )
        let missingFlag = FCMPayload(
            type: "FAILED",
            data: FCMPayloadData(albumId: 57, taskId: nil, isRegeneration: nil),
            error: nil
        )
        let completed = FCMPayload(
            type: "COMPLETED",
            data: FCMPayloadData(albumId: 58, taskId: nil, isRegeneration: false),
            error: nil
        )

        XCTAssertTrue(explicit.isFirstCreationFailure)
        XCTAssertTrue(missingFlag.isFirstCreationFailure)
        XCTAssertFalse(completed.isFirstCreationFailure)
    }

    // 앨범 식별자 없는 FAILED 푸시 -> 앨범 없이 실패 이동 액션
    func test_fcmFailed_withoutAlbumId_mapsToOpenFailedAlbumWithNil() {
        let payload = FCMPayload(type: "FAILED", data: nil, error: nil)

        XCTAssertEqual(payload.toNavigationAction(), .openFailedAlbum(albumId: nil))
    }

    // MARK: - FailedAlbumDestination

    // 처음 생성 실패 앨범 -> 실패한 앨범 정보로 채운 앨범 만들기
    func test_failedAlbumDestination_firstCreationFailure_opensPrefilledMakeAlbum() {
        let detail = Self.makeAlbumDetail(musicUrl: nil, musicStatus: .failed)

        let destination = FailedAlbumDestination.resolve(albumId: 70, detail: detail)

        guard case .makeAlbum(let retrySource) = destination else {
            return XCTFail("앨범 만들기로 이동해야 합니다")
        }
        XCTAssertEqual(retrySource?.albumId, 70)
        XCTAssertEqual(retrySource?.detail.region, detail.region)
    }

    // 음악이 남아 있는 앨범(재생성 실패·늦게 완료) -> 앨범 상세
    func test_failedAlbumDestination_hasMusic_opensAlbumDetail() {
        let detail = Self.makeAlbumDetail(
            musicUrl: URL(string: "https://example.com/song.mp3"),
            musicStatus: .failed
        )

        let destination = FailedAlbumDestination.resolve(albumId: 71, detail: detail)

        guard case .albumDetail(let albumId) = destination else {
            return XCTFail("앨범 상세로 이동해야 합니다")
        }
        XCTAssertEqual(albumId, 71)
    }

    // 조회 실패(삭제됨)·앨범 식별자 없음·아직 생성 중 -> 빈 앨범 만들기
    func test_failedAlbumDestination_unavailable_opensBlankMakeAlbum() {
        let creating = Self.makeAlbumDetail(musicUrl: nil, musicStatus: .creating)
        let cases: [FailedAlbumDestination] = [
            FailedAlbumDestination.resolve(albumId: 72, detail: nil),
            FailedAlbumDestination.resolve(albumId: nil, detail: creating),
            FailedAlbumDestination.resolve(albumId: 73, detail: creating)
        ]

        for destination in cases {
            guard case .makeAlbum(let retrySource) = destination else {
                return XCTFail("앨범 만들기로 이동해야 합니다")
            }
            XCTAssertNil(retrySource)
        }
    }

    // MARK: - CreatingAlbumDestination

    // 완성된 앨범 -> 앨범 상세
    func test_creatingAlbumDestination_completed_opensAlbumDetail() async {
        let detail = Self.makeAlbumDetail(
            musicUrl: URL(string: "https://example.com/song.mp3"),
            musicStatus: .completed
        )

        let destination = await CreatingAlbumDestination.resolve(albumId: 80) { _ in detail }

        guard case .albumDetail(let albumId) = destination else {
            return XCTFail("앨범 상세로 이동해야 합니다")
        }
        XCTAssertEqual(albumId, 80)
    }

    // 재생성에 실패해 이전 음악이 남은 앨범 -> 앨범 상세
    func test_creatingAlbumDestination_regenerationFailed_opensAlbumDetail() async {
        let detail = Self.makeAlbumDetail(
            musicUrl: URL(string: "https://example.com/song.mp3"),
            musicStatus: .failed
        )

        let destination = await CreatingAlbumDestination.resolve(albumId: 81) { _ in detail }

        guard case .albumDetail(let albumId) = destination else {
            return XCTFail("앨범 상세로 이동해야 합니다")
        }
        XCTAssertEqual(albumId, 81)
    }

    // 처음 생성에 실패한 앨범 -> 실패한 앨범 정보로 채운 앨범 만들기
    func test_creatingAlbumDestination_firstCreationFailed_opensPrefilledMakeAlbum() async {
        let detail = Self.makeAlbumDetail(musicUrl: nil, musicStatus: .failed)

        let destination = await CreatingAlbumDestination.resolve(albumId: 82) { _ in detail }

        guard case .makeAlbum(let retrySource) = destination else {
            return XCTFail("앨범 만들기로 이동해야 합니다")
        }
        XCTAssertEqual(retrySource.albumId, 82)
        XCTAssertEqual(retrySource.detail.region, detail.region)
    }

    // 아직 생성 중이거나 음악 정보가 없는 앨범 -> 생성 대기 화면
    func test_creatingAlbumDestination_notFinished_opensCreationLoading() async {
        for musicStatus in [AlbumMusicStatus.creating, nil] {
            let detail = Self.makeAlbumDetail(musicUrl: nil, musicStatus: musicStatus)

            let destination = await CreatingAlbumDestination.resolve(albumId: 83) { _ in detail }

            guard case .creationLoading(let albumId) = destination else {
                return XCTFail("생성 대기 화면으로 이동해야 합니다")
            }
            XCTAssertEqual(albumId, 83)
        }
    }

    // 삭제된 앨범 -> 삭제 안내
    func test_creatingAlbumDestination_albumNotFound_showsDeletedAlbum() async {
        let destination = await CreatingAlbumDestination.resolve(albumId: 84) { _ in
            throw AlbumError.albumNotFound
        }

        guard case .deletedAlbum = destination else {
            return XCTFail("삭제된 앨범으로 안내해야 합니다")
        }
    }

    // 앨범 식별자 없는 알림 -> 조회 없이 삭제 안내
    func test_creatingAlbumDestination_withoutAlbumId_showsDeletedAlbumWithoutFetch() async {
        var fetchCount = 0

        let destination = await CreatingAlbumDestination.resolve(albumId: nil) { _ in
            fetchCount += 1
            return Self.makeAlbumDetail(musicUrl: nil, musicStatus: .creating)
        }

        guard case .deletedAlbum = destination else {
            return XCTFail("삭제된 앨범으로 안내해야 합니다")
        }
        XCTAssertEqual(fetchCount, 0)
    }

    // 네트워크·서버 오류로 상태를 확인하지 못함 -> 생성 대기 화면
    func test_creatingAlbumDestination_fetchFailed_opensCreationLoading() async {
        let errors: [Error] = [URLError(.notConnectedToInternet), AlbumError.serverError]

        for error in errors {
            let destination = await CreatingAlbumDestination.resolve(albumId: 85) { _ in throw error }

            guard case .creationLoading(let albumId) = destination else {
                return XCTFail("생성 대기 화면으로 이동해야 합니다")
            }
            XCTAssertEqual(albumId, 85)
        }
    }

    private static func makeAlbumDetail(musicUrl: URL?, musicStatus: AlbumMusicStatus?) -> AlbumDetail {
        AlbumDetail(
            title: nil,
            coverImageUrl: URL(string: "https://example.com/cover.jpg"),
            region: "제주",
            travelStartDate: "2026-07-01",
            travelEndDate: "2026-07-03",
            musicUrl: musicUrl,
            musicStatus: musicStatus
        )
    }

    // MARK: - NotificationViewModel dedup scenario

    // 같은 albumId에 CREATING/COMPLETED가 섞여 오면 최종 상태(COMPLETED)만 표시
    func test_loadNotifications_sameAlbum_keepsLatestResolvedOne() async {
        let stub = StubAlarmServiceForNotificationFlow()
        stub.fetchResult = .success([
            AlarmResponse(
                alarmId: 1,
                title: "생성 중",
                description: "creating",
                alarmType: "CREATING",
                createdAt: "2026-04-09T10:00:00",
                albumId: 100
            ),
            AlarmResponse(
                alarmId: 2,
                title: "생성 완료",
                description: "completed-1",
                alarmType: "COMPLETED",
                createdAt: "2026-04-09T10:01:00",
                albumId: 100
            ),
            AlarmResponse(
                alarmId: 3,
                title: "생성 완료",
                description: "completed-2",
                alarmType: "COMPLETED",
                createdAt: "2026-04-09T10:02:00",
                albumId: 100
            )
        ])
        let sut = NotificationViewModel(alarmService: stub)

        await sut.loadNotifications()

        XCTAssertEqual(sut.notifications.count, 1)
        XCTAssertEqual(sut.notifications.first?.id, "3")
        if case .completed(let albumId) = sut.notifications.first?.type {
            XCTAssertEqual(albumId, "100")
        } else {
            XCTFail("기대 타입(.completed)과 다릅니다.")
        }
    }

    // 같은 albumId에 CREATING만 여러 건이면 최신 CREATING 표시
    func test_loadNotifications_sameAlbumCreatingOnly_keepsLatestCreatingOne() async {
        let stub = StubAlarmServiceForNotificationFlow()
        stub.fetchResult = .success([
            AlarmResponse(
                alarmId: 10,
                title: "생성 중",
                description: "creating-1",
                alarmType: "CREATING",
                createdAt: "2026-04-09T11:00:00",
                albumId: 200
            ),
            AlarmResponse(
                alarmId: 11,
                title: "생성 중",
                description: "creating-2",
                alarmType: "CREATING",
                createdAt: "2026-04-09T11:01:00",
                albumId: 200
            )
        ])
        let sut = NotificationViewModel(alarmService: stub)

        await sut.loadNotifications()

        XCTAssertEqual(sut.notifications.count, 1)
        XCTAssertEqual(sut.notifications.first?.id, "11")
        if case .generating = sut.notifications.first?.type {
            // expected
        } else {
            XCTFail("기대 타입(.generating)과 다릅니다.")
        }
    }

    // 같은 albumId에서 예전 COMPLETED 후 새 CREATING이 오면 최신 CREATING 표시
    func test_loadNotifications_sameAlbumOldCompletedAndNewCreating_keepsLatestCreatingOne() async {
        let stub = StubAlarmServiceForNotificationFlow()
        stub.fetchResult = .success([
            AlarmResponse(
                alarmId: 30,
                title: "생성 완료",
                description: "completed",
                alarmType: "COMPLETED",
                createdAt: "2026-04-09T12:00:00",
                albumId: 400
            ),
            AlarmResponse(
                alarmId: 31,
                title: "생성 중",
                description: "creating",
                alarmType: "CREATING",
                createdAt: "2026-04-09T12:05:00",
                albumId: 400
            )
        ])
        let sut = NotificationViewModel(alarmService: stub)

        await sut.loadNotifications()

        XCTAssertEqual(sut.notifications.count, 1)
        XCTAssertEqual(sut.notifications.first?.id, "31")
        if case .generating(let albumId) = sut.notifications.first?.type {
            XCTAssertEqual(albumId, "400")
        } else {
            XCTFail("기대 타입(.generating)과 다릅니다.")
        }
    }

    // 같은 albumId에서 CREATING 후 FAILED가 오면 최신 FAILED 표시
    func test_loadNotifications_sameAlbumCreatingAndFailed_keepsLatestFailedOne() async {
        let stub = StubAlarmServiceForNotificationFlow()
        stub.fetchResult = .success([
            AlarmResponse(
                alarmId: 40,
                title: "생성 중",
                description: "creating",
                alarmType: "CREATING",
                createdAt: "2026-04-09T13:00:00",
                albumId: 500
            ),
            AlarmResponse(
                alarmId: 41,
                title: "생성 실패",
                description: "failed",
                alarmType: "FAILED",
                createdAt: "2026-04-09T13:02:00",
                albumId: 500
            )
        ])
        let sut = NotificationViewModel(alarmService: stub)

        await sut.loadNotifications()

        XCTAssertEqual(sut.notifications.count, 1)
        XCTAssertEqual(sut.notifications.first?.id, "41")
        if case .failed = sut.notifications.first?.type {
            // expected
        } else {
            XCTFail("기대 타입(.failed)과 다릅니다.")
        }
    }

    // 알림 목록은 createdAt 기준 최신순(내림차순)으로 정렬되
    func test_loadNotifications_sortsByLatestCreatedAtFirst() async {
        let stub = StubAlarmServiceForNotificationFlow()
        stub.fetchResult = .success([
            AlarmResponse(
                alarmId: 21,
                title: "오래된 알림",
                description: "old",
                alarmType: "FAILED",
                createdAt: "2026-04-09T10:00:00",
                albumId: nil
            ),
            AlarmResponse(
                alarmId: 22,
                title: "가장 최신 알림",
                description: "latest",
                alarmType: "COMPLETED",
                createdAt: "2026-04-09T10:03:00",
                albumId: 301
            ),
            AlarmResponse(
                alarmId: 23,
                title: "중간 알림",
                description: "middle",
                alarmType: "CREATING",
                createdAt: "2026-04-09T10:02:00",
                albumId: 302
            )
        ])
        let sut = NotificationViewModel(alarmService: stub)

        await sut.loadNotifications()

        XCTAssertEqual(sut.notifications.map(\.id), ["22", "23", "21"])
    }
}
