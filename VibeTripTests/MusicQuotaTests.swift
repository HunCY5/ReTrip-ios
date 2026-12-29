//
//  MusicQuotaTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import XCTest
@testable import VibeTrip

// MARK: - MusicQuotaModelTests

@MainActor
final class MusicQuotaModelTests: XCTestCase {

    // 남은 횟수와 안내 문구 (제한보다 많이 사용한 기록이 있어도 0 아래로 내려가지 않음)
    func test_remaining_andGuide() async {
        let cases: [(limit: Int?, used: Int, remaining: Int?, isExhausted: Bool, guide: String?)] = [
            (5, 0, 5, false, "오늘 5번 더 만들 수 있어요."),
            (5, 2, 3, false, "오늘 3번 더 만들 수 있어요."),
            (5, 5, 0, true, "오늘 횟수를 모두 사용했어요."),
            (5, 6, 0, true, "오늘 횟수를 모두 사용했어요."),
            (0, 0, 0, true, "오늘 횟수를 모두 사용했어요."),
            (nil, 9, nil, false, nil)
        ]
        for testCase in cases {
            let quota = MusicQuota(dailyLimit: testCase.limit, usedCount: testCase.used)
            XCTAssertEqual(quota.remainingCount, testCase.remaining, "\(testCase)")
            XCTAssertEqual(quota.isExhausted, testCase.isExhausted, "\(testCase)")
            XCTAssertEqual(quota.remainingGuide, testCase.guide, "\(testCase)")
        }
    }

    // 팝업 내용: 제한 횟수가 있을 때만 횟수 안내 포함
    func test_exhaustedMessage() async {
        XCTAssertEqual(
            MusicQuota(dailyLimit: 5, usedCount: 5).exhaustedMessage,
            "음악은 하루 5번까지 만들 수 있어요.\n자정이 지나면 다시 만들 수 있어요."
        )
        XCTAssertEqual(MusicQuota(dailyLimit: 0, usedCount: 0).exhaustedMessage, "자정이 지나면 다시 만들 수 있어요.")
    }
}

// MARK: - MusicQuotaServiceTests

@MainActor
final class MusicQuotaServiceTests: XCTestCase {

    private var sut: MusicQuotaService!

    override func setUp() async throws {
        try await super.setUp()
        SupabaseStubURLProtocol.reset()
        sut = MusicQuotaService(supabase: SupabaseTestClient.make())
    }

    override func tearDown() async throws {
        SupabaseStubURLProtocol.reset()
        sut = nil
        try await super.tearDown()
    }

    // 하루 제한과 사용 횟수 조회, 제한이 비어 있으면 무제한
    func test_fetchQuota_success() async throws {
        let cases: [(json: String, expected: MusicQuota)] = [
            (#"{"daily_limit":5,"used_count":2}"#, MusicQuota(dailyLimit: 5, usedCount: 2)),
            (#"{"daily_limit":null,"used_count":7}"#, MusicQuota(dailyLimit: nil, usedCount: 7))
        ]
        for testCase in cases {
            SupabaseStubURLProtocol.handler = { SupabaseStub.response(testCase.json, for: $0) }

            let quota = try await sut.fetchQuota()

            XCTAssertEqual(quota, testCase.expected)
            XCTAssertEqual(SupabaseStubURLProtocol.capturedRequests.last?.url?.path, "/rest/v1/rpc/get_my_music_quota")
        }
    }

    // 서버 오류 -> 에러
    func test_fetchQuota_failure_throws() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(#"{"message":"error"}"#, statusCode: 500, for: $0) }

        do {
            _ = try await sut.fetchQuota()
            XCTFail("에러가 throw되어야 합니다")
        } catch {}
    }
}
