//
//  AppUpdateTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import XCTest
@testable import VibeTrip

// MARK: - StubAppUpdateService

// 지정한 결과를 반환하고 호출 횟수를 기록
private final class StubAppUpdateService: AppUpdateServiceProtocol {

    var result: Result<String, Error>
    // true: resume 호출 전까지 응답 보류
    var holdsResponse = false
    private(set) var callCount = 0
    private var continuation: CheckedContinuation<Void, Never>?

    init(result: Result<String, Error>) {
        self.result = result
    }

    func fetchMinimumVersion() async throws -> AppVersion {
        callCount += 1
        if holdsResponse {
            await withCheckedContinuation { continuation = $0 }
        }
        return try AppVersion(result.get())!
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

// MARK: - AppVersionTests

@MainActor
final class AppVersionTests: XCTestCase {

    private func version(_ string: String) throws -> AppVersion {
        try XCTUnwrap(AppVersion(string), string)
    }

    // 문자열이 아닌 자리별 숫자로 비교
    func test_compare_usesNumericOrder() async throws {
        XCTAssertLessThan(try version("1.9"), try version("1.10"))
        XCTAssertLessThan(try version("1.9.0"), try version("1.10.0"))
        XCTAssertLessThan(try version("1.0.9"), try version("1.0.10"))
        XCTAssertLessThan(try version("1.9.9"), try version("2.0"))
        XCTAssertLessThan(try version("1.2"), try version("1.2.1"))
        XCTAssertFalse(try version("1.0.10") < version("1.0.9"))
    }

    // 생략된 자리는 0으로 취급
    func test_compare_treatsMissingComponentsAsZero() async throws {
        XCTAssertEqual(try version("1.2"), try version("1.2.0"))
        XCTAssertEqual(try version("1"), try version("1.0.0"))
        XCTAssertFalse(try version("1.2") < version("1.2.0"))
        XCTAssertFalse(try version("1.2.0") < version("1.2"))
    }

    func test_init_invalidFormat_returnsNil() async {
        for string in ["", "1.", ".1", "1..2", "v1.0", "1.0-beta", "1.0 ", "-1.0"] {
            XCTAssertNil(AppVersion(string), string)
        }
    }
}

// MARK: - AppUpdateServiceTests

@MainActor
final class AppUpdateServiceTests: XCTestCase {

    private enum Fixture {
        static let bundleIdentifier = "com.swyp.VibeTrip.test"
        static let path = "/rest/v1/app_version_policy"
    }

    private var sut: AppUpdateService!

    override func setUp() async throws {
        try await super.setUp()
        SupabaseStubURLProtocol.reset()
        sut = AppUpdateService(supabase: SupabaseTestClient.make(), bundleIdentifier: Fixture.bundleIdentifier)
    }

    override func tearDown() async throws {
        SupabaseStubURLProtocol.reset()
        sut = nil
        try await super.tearDown()
    }

    // 로그인하지 않은 상태에서 이 앱의 번들 ID로 조회
    func test_fetchMinimumVersion_success() async throws {
        SupabaseStubURLProtocol.handler = { SupabaseStub.response(#"[{"minimum_version":"1.0.10"}]"#, for: $0) }

        let version = try await sut.fetchMinimumVersion()

        XCTAssertEqual(version, AppVersion("1.0.10"))
        let request = try XCTUnwrap(SupabaseStubURLProtocol.capturedRequests.first)
        XCTAssertEqual(request.url?.path, Fixture.path)
        XCTAssertEqual(SupabaseStub.queryValue("bundle_id", in: request), "eq.\(Fixture.bundleIdentifier)")
    }

    // 값 없음·잘못된 형식·서버 오류·네트워크 오류 -> 에러
    func test_fetchMinimumVersion_failure_throws() async {
        let handlers: [(name: String, handler: (URLRequest) throws -> (HTTPURLResponse, Data))] = [
            ("값 없음", { SupabaseStub.response("[]", for: $0) }),
            ("잘못된 형식", { SupabaseStub.response(#"[{"minimum_version":"latest"}]"#, for: $0) }),
            ("서버 오류", { SupabaseStub.response(#"{"message":"error"}"#, statusCode: 500, for: $0) }),
            ("네트워크 오류", { _ in throw URLError(.notConnectedToInternet) })
        ]

        for (name, handler) in handlers {
            SupabaseStubURLProtocol.handler = handler
            do {
                _ = try await sut.fetchMinimumVersion()
                XCTFail("에러가 throw되어야 합니다: \(name)")
            } catch {}
        }
    }
}

// MARK: - AppUpdateViewModelTests

@MainActor
final class AppUpdateViewModelTests: XCTestCase {

    // 현재 버전이 최소 지원 버전보다 낮을 때만 업데이트 필요
    func test_check_requiresUpdateOnlyWhenBelowMinimum() async {
        let cases: [(current: String, minimum: String, expected: Bool)] = [
            ("1.0.9", "1.0.10", true),
            ("1.0.10", "1.0.10", false),
            ("1.1", "1.0.10", false),
            ("1.0.10", "1.0.0", false)
        ]

        for testCase in cases {
            let service = StubAppUpdateService(result: .success(testCase.minimum))
            let sut = AppUpdateViewModel(service: service, currentVersion: testCase.current)

            await sut.checkMinimumVersion()

            XCTAssertEqual(sut.isUpdateRequired, testCase.expected, "\(testCase)")
        }
    }

    // 처음 확인 실패 -> 앱 사용을 막지 않음
    func test_check_failure_doesNotRequireUpdate() async {
        let service = StubAppUpdateService(result: .failure(URLError(.notConnectedToInternet)))
        let sut = AppUpdateViewModel(service: service, currentVersion: "1.0.0")

        await sut.checkMinimumVersion()

        XCTAssertFalse(sut.isUpdateRequired)
    }

    // 업데이트가 필요한 상태에서 확인 실패 -> 상태 유지
    func test_check_failureAfterRequired_keepsRequired() async {
        let service = StubAppUpdateService(result: .success("2.0.0"))
        let sut = AppUpdateViewModel(service: service, currentVersion: "1.0.0")
        await sut.checkMinimumVersion()

        service.result = .failure(URLError(.notConnectedToInternet))
        await sut.checkMinimumVersion()

        XCTAssertTrue(sut.isUpdateRequired)
    }

    // 최소 지원 버전을 다시 낮추면 해제
    func test_check_minimumLowered_clearsRequired() async {
        let service = StubAppUpdateService(result: .success("2.0.0"))
        let sut = AppUpdateViewModel(service: service, currentVersion: "1.0.0")
        await sut.checkMinimumVersion()
        XCTAssertTrue(sut.isUpdateRequired)

        service.result = .success("1.0.0")
        await sut.checkMinimumVersion()

        XCTAssertFalse(sut.isUpdateRequired)
    }

    // 현재 버전을 알 수 없음 -> 조회하지 않고 막지 않음
    func test_check_unknownCurrentVersion_skips() async {
        let service = StubAppUpdateService(result: .success("2.0.0"))
        let sut = AppUpdateViewModel(service: service, currentVersion: nil)

        await sut.checkMinimumVersion()

        XCTAssertFalse(sut.isUpdateRequired)
        XCTAssertEqual(service.callCount, 0)
    }

    // 확인 중 다시 호출 -> 조회는 1회, 끝난 뒤에는 다시 조회 가능
    func test_check_whileChecking_fetchesOnce() async {
        let service = StubAppUpdateService(result: .success("2.0.0"))
        service.holdsResponse = true
        let sut = AppUpdateViewModel(service: service, currentVersion: "1.0.0")

        let firstCheck = Task { await sut.checkMinimumVersion() }
        while service.callCount == 0 { await Task.yield() }
        await sut.checkMinimumVersion()
        XCTAssertEqual(service.callCount, 1)

        service.holdsResponse = false
        service.resume()
        await firstCheck.value
        await sut.checkMinimumVersion()

        XCTAssertTrue(sut.isUpdateRequired)
        XCTAssertEqual(service.callCount, 2)
    }
}

// MARK: - AppUpdateWindowPresenterTests

@MainActor
final class AppUpdateWindowPresenterTests: XCTestCase {

    private var scene: UIWindowScene!
    private var sut: AppUpdateWindowPresenter!

    override func setUp() async throws {
        try await super.setUp()
        scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        sut = AppUpdateWindowPresenter()
    }

    override func tearDown() async throws {
        sut.hide()
        sut = nil
        scene = nil
        try await super.tearDown()
    }

    // 화면에 표시 중인 안내 창
    private var visibleWindows: [UIWindow] {
        scene.windows.filter { $0.windowLevel == .alert && !$0.isHidden }
    }

    // 여러 번 표시해도 창은 하나, 숨긴 뒤에는 다시 표시 가능
    func test_show_repeated_keepsSingleWindow() async throws {
        sut.show()
        let firstWindow = try XCTUnwrap(visibleWindows.first)

        sut.show()
        XCTAssertEqual(visibleWindows.count, 1)
        XCTAssertTrue(visibleWindows.first === firstWindow)

        sut.hide()
        XCTAssertTrue(visibleWindows.isEmpty)

        sut.show()
        XCTAssertEqual(visibleWindows.count, 1)
    }

    // 기존 창이 현재 화면에서 분리됨 -> 새 창으로 다시 표시
    func test_show_afterWindowDetached_showsAgain() async throws {
        sut.show()
        try XCTUnwrap(visibleWindows.first).windowScene = nil
        XCTAssertTrue(visibleWindows.isEmpty)

        sut.show()

        XCTAssertEqual(visibleWindows.count, 1)
    }
}
