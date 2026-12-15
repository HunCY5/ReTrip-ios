//
//  AlarmServiceTests.swift
//  VibeTrip
//
//  Created by CHOI on 4/7/26.
//

// 알림 목록 조회·삭제의 Supabase 요청 구성과 응답 변환 검증
// - 실제 네트워크 대신 SupabaseStubURLProtocol이 응답 반환

import XCTest
import Supabase
@testable import VibeTrip

// MARK: - AlarmServiceTests

final class AlarmServiceTests: XCTestCase {

    // MARK: - Constants

    private enum Constants {
        static let alarmId = 15
        static let albumId = 42
        static let alarmPath = "/rest/v1/alarm"
        static let singleObjectAccept = "application/vnd.pgrst.object+json"
        static let createdAt = "2026-12-11T03:12:45.123456+00:00"
        static let createdAtWithoutFraction = "2026-12-11T03:12:45+00:00"
        static let regenerationFailedDescription = "이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요."
    }

    // MARK: - Properties

    private var client: SupabaseClient!
    private var sut: AlarmService!

    // MARK: - Lifecycle

    override func setUp() {
        super.setUp()
        SupabaseStubURLProtocol.reset()
        client = SupabaseTestClient.make()
        sut = AlarmService(supabase: client)
    }

    override func tearDown() {
        SupabaseStubURLProtocol.reset()
        client = nil
        sut = nil
        super.tearDown()
    }

    // MARK: - fetchAlarms

    // 조회 결과 -> AlarmResponse 변환 (작성 시각은 소수 초 제거, 앨범이 지워진 알림은 albumId nil)
    func test_fetchAlarms_mapsRowsToResponses() async throws {
        let json = """
        [
          {"id":16,"title":"앨범 생성 완료!","description":"완성 문구","alarm_type":"COMPLETED",
           "album_id":\(Constants.albumId),"created_at":"\(Constants.createdAt)"},
          {"id":\(Constants.alarmId),"title":"앨범 생성에 실패했습니다","description":"앨범 만들기를 다시 시도해 주세요.",
           "alarm_type":"FAILED","album_id":null,"created_at":"2026-12-11T12:00:00+09:00"}
        ]
        """
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let result = try await sut.fetchAlarms()

        XCTAssertEqual(result.map(\.alarmId), [16, Constants.alarmId])
        let completed = result[0]
        XCTAssertEqual(completed.title, "앨범 생성 완료!")
        XCTAssertEqual(completed.description, "완성 문구")
        XCTAssertEqual(completed.alarmType, "COMPLETED")
        XCTAssertEqual(completed.albumId, Constants.albumId)
        XCTAssertEqual(completed.createdAt, Constants.createdAtWithoutFraction)

        let failed = result[1]
        XCTAssertEqual(failed.alarmType, "FAILED")
        XCTAssertNil(failed.albumId)
        XCTAssertEqual(failed.createdAt, "2026-12-11T12:00:00+09:00")
    }

    // 변환한 작성 시각은 알림 화면의 날짜 해석으로 정확히 읽혀야 함
    func test_fetchAlarms_createdAt_isParsedByNotificationItem() async throws {
        let json = """
        [{"id":1,"title":"t","description":"d","alarm_type":"CREATING","album_id":1,"created_at":"\(Constants.createdAt)"}]
        """
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(json, for: $0) }

        let result = try await sut.fetchAlarms()
        let item = try XCTUnwrap(result.first?.toNotificationItem())

        let expected = try XCTUnwrap(ISO8601DateFormatter().date(from: Constants.createdAtWithoutFraction))
        XCTAssertEqual(item.createdAt, expected)
    }

    // 알림 테이블을 최신순으로 필요한 컬럼만 조회
    func test_fetchAlarms_buildsQuery() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response("[]", for: $0) }

        _ = try await sut.fetchAlarms()

        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, Constants.alarmPath)
        XCTAssertEqual(
            SupabaseStub.queryValue("select", in: request),
            "id,title,description,alarm_type,album_id,created_at"
        )
        XCTAssertEqual(SupabaseStub.queryValue("order", in: request)?.hasPrefix("id.desc"), true)
    }

    // 조회 실패 -> throw
    func test_fetchAlarms_serverError_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) }

        do {
            _ = try await sut.fetchAlarms()
            XCTFail("조회 실패 시 throw되어야 합니다")
        } catch {}
    }

    // MARK: - deleteAlarm

    // 해당 알림 1건 삭제 요청 (삭제된 행을 단건으로 반환받음)
    func test_deleteAlarm_deletesSingleRow() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(#"{"id":\#(Constants.alarmId)}"#, for: $0) }

        try await sut.deleteAlarm(alarmId: Constants.alarmId)

        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.path, Constants.alarmPath)
        XCTAssertEqual(SupabaseStub.queryValue("id", in: request), "eq.\(Constants.alarmId)")
        XCTAssertEqual(SupabaseStub.queryValue("select", in: request), "id")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), Constants.singleObjectAccept)
    }

    // 본인 알림이 아니거나 이미 삭제되어 0건 삭제 -> throw
    func test_deleteAlarm_noRowDeleted_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.notFoundJSON, statusCode: 406, for: $0) }

        do {
            try await sut.deleteAlarm(alarmId: Constants.alarmId)
            XCTFail("삭제된 알림이 없으면 throw되어야 합니다")
        } catch {}
    }

    // 삭제 실패 -> throw
    func test_deleteAlarm_serverError_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Self.errorJSON, statusCode: 500, for: $0) }

        do {
            try await sut.deleteAlarm(alarmId: Constants.alarmId)
            XCTFail("삭제 실패 시 throw되어야 합니다")
        } catch {}
    }

    // MARK: - toNotificationItem

    // 실패 알림 -> 실패한 앨범 식별자 포함, 서버 문구 그대로 표시 (재생성 실패 안내 유지)
    func test_toNotificationItem_failed_keepsAlbumIdAndServerDescription() throws {
        let response = AlarmResponse(
            alarmId: Constants.alarmId,
            title: "음악 재생성에 실패했습니다",
            description: Constants.regenerationFailedDescription,
            alarmType: "FAILED",
            createdAt: Constants.createdAtWithoutFraction,
            albumId: Constants.albumId
        )

        let item = try XCTUnwrap(response.toNotificationItem())

        guard case .failed(let albumId) = item.type else {
            return XCTFail("실패 알림으로 변환되어야 합니다")
        }
        XCTAssertEqual(albumId, String(Constants.albumId))
        XCTAssertEqual(item.body, Constants.regenerationFailedDescription)
    }

    // 앨범이 지워진 실패 알림 -> 앨범 식별자 없이 변환
    func test_toNotificationItem_failedWithoutAlbum_hasNilAlbumId() throws {
        let response = AlarmResponse(
            alarmId: Constants.alarmId,
            title: "앨범 생성에 실패했습니다",
            description: "앨범 만들기를 다시 시도해 주세요.",
            alarmType: "FAILED",
            createdAt: Constants.createdAtWithoutFraction,
            albumId: nil
        )

        let item = try XCTUnwrap(response.toNotificationItem())

        guard case .failed(let albumId) = item.type else {
            return XCTFail("실패 알림으로 변환되어야 합니다")
        }
        XCTAssertNil(albumId)
    }

    // MARK: - Fixtures

    private static let errorJSON =
        #"{"code":"XX000","message":"internal error","details":null,"hint":null}"#
    private static let notFoundJSON =
        #"{"code":"PGRST116","message":"JSON object requested, multiple (or no) rows returned","details":null,"hint":null}"#
}
