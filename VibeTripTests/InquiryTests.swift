//
//  InquiryTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import XCTest
@testable import VibeTrip

// MARK: - StubInquiryService

// 지정한 결과를 반환하고 전달된 문의를 기록
private final class StubInquiryService: InquiryServiceProtocol {

    var result: Result<Void, Error> = .success(())
    // true: resume 호출 전까지 응답 보류
    var holdsResponse = false
    private(set) var requests: [InquiryRequest] = []
    private var continuation: CheckedContinuation<Void, Never>?

    func sendInquiry(_ request: InquiryRequest) async throws {
        requests.append(request)
        if holdsResponse {
            await withCheckedContinuation { continuation = $0 }
        }
        try result.get()
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

// MARK: - InquiryServiceTests

@MainActor
final class InquiryServiceTests: XCTestCase {

    private enum Fixture {
        static let path = "/functions/v1/send-inquiry"
        static let deviceInfo = InquiryDeviceInfo(appVersion: "1.0.10", osVersion: "26.5.0", deviceModel: "iPhone18,1")
        static let errorJSON = #"{"error":"error"}"#
    }

    private var sut: InquiryService!

    override func setUp() async throws {
        try await super.setUp()
        SupabaseStubURLProtocol.reset()
        sut = InquiryService(supabase: SupabaseTestClient.make(), deviceInfo: Fixture.deviceInfo)
    }

    override func tearDown() async throws {
        SupabaseStubURLProtocol.reset()
        sut = nil
        try await super.tearDown()
    }

    private func makeRequest(category: InquiryCategory = .bug) -> InquiryRequest {
        InquiryRequest(category: category, replyEmail: "traveler@example.com", content: "문의 내용")
    }

    // 유형별 서버 값, 이메일, 내용과 앱·기기 정보 전달
    func test_sendInquiry_sendsAllFields() async throws {
        let cases: [(category: InquiryCategory, serverValue: String)] = [
            (.bug, "BUG"), (.suggestion, "SUGGESTION"), (.etc, "ETC")
        ]
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(#"{"received":true}"#, for: $0) }

        for testCase in cases {
            try await sut.sendInquiry(makeRequest(category: testCase.category))

            let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.last)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, Fixture.path)
            let body = try SupabaseStub.jsonBody(of: request)
            XCTAssertEqual(body["category"] as? String, testCase.serverValue)
            XCTAssertEqual(body["replyEmail"] as? String, "traveler@example.com")
            XCTAssertEqual(body["content"] as? String, "문의 내용")
            XCTAssertEqual(body["appVersion"] as? String, "1.0.10")
            XCTAssertEqual(body["osVersion"] as? String, "26.5.0")
            XCTAssertEqual(body["deviceModel"] as? String, "iPhone18,1")
        }
    }

    // 하루 문의 횟수를 넘음 -> tooManyRequests
    func test_sendInquiry_tooManyRequests() async {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(Fixture.errorJSON, statusCode: 429, for: $0) }

        do {
            try await sut.sendInquiry(makeRequest())
            XCTFail("에러가 throw되어야 합니다")
        } catch InquiryError.tooManyRequests {
        } catch {
            XCTFail("예상하지 못한 에러: \(error)")
        }
    }

    // 서버 오류·네트워크 오류 -> tooManyRequests가 아닌 에러
    func test_sendInquiry_failure_throws() async {
        let handlers: [(name: String, handler: (URLRequest) throws -> (HTTPURLResponse, Data))] = [
            ("서버 오류", { SupabaseStub.response(Fixture.errorJSON, statusCode: 500, for: $0) }),
            ("네트워크 오류", { _ in throw URLError(.notConnectedToInternet) })
        ]

        for (name, handler) in handlers {
            SupabaseStubURLProtocol.handler = handler
            do {
                try await sut.sendInquiry(makeRequest())
                XCTFail("에러가 throw되어야 합니다: \(name)")
            } catch {
                XCTAssertFalse(error is InquiryError, name)
            }
        }
    }

    // 실제 앱·기기 정보가 서버에서 허용하는 형식인지
    func test_currentDeviceInfo_matchesServerFormat() async {
        let info = InquiryDeviceInfo.current
        for value in [info.appVersion, info.osVersion, info.deviceModel] {
            XCTAssertNotNil(value.range(of: "^[0-9A-Za-z.,_-]{1,50}$", options: .regularExpression), value)
        }
    }
}

// MARK: - InquiryViewModelTests

@MainActor
final class InquiryViewModelTests: XCTestCase {

    private var service: StubInquiryService!
    private var sut: InquiryViewModel!

    override func setUp() async throws {
        try await super.setUp()
        service = StubInquiryService()
        sut = makeSUT()
    }

    override func tearDown() async throws {
        sut = nil
        service = nil
        try await super.tearDown()
    }

    private func makeSUT(memberEmail: String? = "traveler@example.com") -> InquiryViewModel {
        InquiryViewModel(memberEmail: memberEmail, service: service)
    }

    private func fillInput() {
        sut.category = .suggestion
        sut.content = "문의 내용"
    }

    // 회원 이메일 미리 채우기, 이메일이 없거나 애플 가림 주소이면 비움
    func test_init_prefillsReplyEmail() async {
        let cases: [(memberEmail: String?, expected: String)] = [
            ("traveler@example.com", "traveler@example.com"),
            ("abc123@privaterelay.appleid.com", ""),
            ("ABC123@PrivateRelay.AppleID.com", ""),
            (nil, "")
        ]
        for testCase in cases {
            sut = makeSUT(memberEmail: testCase.memberEmail)
            XCTAssertEqual(sut.replyEmail, testCase.expected)
        }
    }

    // 앞뒤 공백을 제거해 전송하고 완료 처리
    func test_send_success() async {
        sut.category = .suggestion
        sut.replyEmail = " traveler@example.com "
        sut.content = "\n문의 내용\n"

        await sut.send()

        XCTAssertEqual(service.requests.count, 1)
        XCTAssertEqual(service.requests.first?.category, .suggestion)
        XCTAssertEqual(service.requests.first?.replyEmail, "traveler@example.com")
        XCTAssertEqual(service.requests.first?.content, "문의 내용")
        XCTAssertTrue(sut.isSent)
        XCTAssertFalse(sut.isSending)
        XCTAssertNil(sut.toastMessage)
    }

    // 빠지거나 잘못된 입력 -> 전송하지 않고 필요한 항목 안내
    func test_send_invalidInput_showsMessage() async {
        let cases: [(category: InquiryCategory?, email: String, content: String, message: String)] = [
            (nil, "traveler@example.com", "문의 내용", "문의 유형을 선택해 주세요."),
            (.bug, " ", "문의 내용", "답장받을 이메일을 입력해 주세요."),
            (.bug, "traveler", "문의 내용", "이메일 형식을 확인해 주세요."),
            (.bug, "traveler@example", "문의 내용", "이메일 형식을 확인해 주세요."),
            (.bug, "a b@example.com", "문의 내용", "이메일 형식을 확인해 주세요."),
            (.bug, "traveler@example.com", " \n ", "문의 내용을 작성해 주세요.")
        ]
        for testCase in cases {
            sut.category = testCase.category
            sut.replyEmail = testCase.email
            sut.content = testCase.content

            await sut.send()

            XCTAssertEqual(sut.toastMessage, testCase.message)
        }
        XCTAssertTrue(service.requests.isEmpty)
        XCTAssertFalse(sut.isSent)
    }

    // 전송 실패 -> 실패 안내, 작성한 내용 유지, 다시 보내기 가능
    func test_send_failure_keepsInputAndAllowsRetry() async {
        fillInput()
        service.result = .failure(TestError.stubbed)

        await sut.send()

        XCTAssertEqual(sut.toastMessage, "문의를 보내지 못했어요.")
        XCTAssertEqual(sut.content, "문의 내용")
        XCTAssertFalse(sut.isSent)

        service.result = .success(())
        await sut.send()

        XCTAssertTrue(sut.isSent)
    }

    // 하루 문의 횟수를 넘음 -> 횟수 안내
    func test_send_tooManyRequests_showsLimitMessage() async {
        fillInput()
        service.result = .failure(InquiryError.tooManyRequests)

        await sut.send()

        XCTAssertEqual(sut.toastMessage, "오늘은 더 이상 문의를 보낼 수 없어요.")
        XCTAssertFalse(sut.isSent)
    }

    // 전송 중이거나 이미 보낸 뒤 다시 보내기 -> 요청은 1회
    func test_send_repeated_requestsOnce() async {
        fillInput()
        service.holdsResponse = true

        let firstSend = Task { await sut.send() }
        while service.requests.isEmpty { await Task.yield() }
        XCTAssertTrue(sut.isSending)
        await sut.send()

        service.resume()
        await firstSend.value
        await sut.send()

        XCTAssertEqual(service.requests.count, 1)
        XCTAssertTrue(sut.isSent)
    }

    // 최대 글자 수까지만 유지, 여러 문자 코드로 된 이모지는 중간에서 자르지 않음
    func test_limitContentLength() async {
        let max = InquiryViewModel.maxContentLength
        sut.content = String(repeating: "가", count: max)
        sut.limitContentLength()
        XCTAssertEqual(sut.contentLength, max)

        sut.content += "나"
        sut.limitContentLength()
        XCTAssertEqual(sut.content, String(repeating: "가", count: max))

        sut.content = String(repeating: "가", count: max - 1) + "👨‍👩‍👧"
        sut.limitContentLength()
        XCTAssertEqual(sut.content, String(repeating: "가", count: max - 1))
    }

    // 작성한 내용이 있을 때만 나가기 확인 필요
    func test_hasUnsavedChanges() async {
        sut.category = .bug
        sut.content = " \n"
        XCTAssertFalse(sut.hasUnsavedChanges)

        sut.content = "문의"
        XCTAssertTrue(sut.hasUnsavedChanges)
    }
}
