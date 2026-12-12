//
//  MyPageViewModelTests.swift
//  VibeTrip
//
//  Created by CHOI on 4/3/26.
//

import XCTest
@testable import VibeTrip

@MainActor
final class MyPageViewModelTests: XCTestCase {

    private var mockUserService: MockUserService!
    private var mockKeychainService: MockKeychainService!
    private var mockSessionAuthService: MockSessionAuthService!
    private var mockAppleAuthService: MockAppleAuthService!
    private var mockKakaoAuthService: MockKakaoAuthService!
    private var sut: MyPageViewModel!

    override func setUp() {
        super.setUp()
        mockUserService = MockUserService()
        mockKeychainService = MockKeychainService()
        mockSessionAuthService = MockSessionAuthService()
        mockAppleAuthService = MockAppleAuthService()
        mockKakaoAuthService = MockKakaoAuthService()
        sut = MyPageViewModel(
            userService: mockUserService,
            keychainService: mockKeychainService,
            sessionAuthService: mockSessionAuthService,
            appleAuthService: mockAppleAuthService,
            kakaoAuthService: mockKakaoAuthService
        )
    }

    override func tearDown() {
        mockUserService = nil
        mockKeychainService = nil
        mockSessionAuthService = nil
        mockAppleAuthService = nil
        mockKakaoAuthService = nil
        sut = nil
        super.tearDown()
    }

    // 프로필 조회 성공 시 userProfile, albumCount, logCount 정상 설정
    func test_loadProfile_success() async {
        await sut.loadProfile()

        XCTAssertNotNil(sut.userProfile)
        XCTAssertEqual(sut.userProfile?.nickname, UserProfile.mock.nickname)
        XCTAssertEqual(sut.userProfile?.email, UserProfile.mock.email)
        XCTAssertEqual(sut.albumCount, UserProfile.mock.albumCount)
        XCTAssertEqual(sut.logCount, UserProfile.mock.albumLogCount)
        XCTAssertNil(sut.toastMessage)
    }

    // 프로필 조회 실패 시 토스트 메시지 표시
    func test_loadProfile_failure_showsToast() async {
        mockUserService.stubbedError = APIClientError.networkError(URLError(.notConnectedToInternet))

        await sut.loadProfile()

        XCTAssertNil(sut.userProfile)
        XCTAssertEqual(sut.toastMessage, "프로필을 불러오지 못했어요.")
    }

    // 프로필 조회 중 isLoading 상태 전환
    func test_loadProfile_togglesIsLoading() async {
        XCTAssertFalse(sut.isLoading)

        await sut.loadProfile()

        XCTAssertFalse(sut.isLoading)
    }

    // MARK: - 로그아웃

    // 로그아웃 Task 종료 대기 헬퍼 (최대 1초)
    private func waitForLogout(_ appState: AppState) async {
        for _ in 0..<100 where appState.isLoggedIn != false {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    // 로그아웃: 현재 기기 기준 세션 종료 요청 후 로그인 화면 전환 및 완료 토스트
    func test_logout_signsOutAndShowsLoginScreen() async {
        let appState = AppState(sessionAuthService: MockSessionAuthService())
        appState.isLoggedIn = true

        sut.logout(appState: appState)
        await waitForLogout(appState)

        XCTAssertEqual(mockSessionAuthService.signedOutDeviceId, UIDevice.current.identifierForVendor?.uuidString ?? "")
        XCTAssertEqual(appState.isLoggedIn, false)
        XCTAssertEqual(appState.toastPayload?.message, "로그아웃이 완료되었습니다")
        XCTAssertFalse(sut.isLoading)
    }

    // 로그아웃: 기존 서버 토큰도 함께 제거
    func test_logout_clearsLegacyKeychainTokens() async {
        let appState = AppState(sessionAuthService: MockSessionAuthService())
        appState.isLoggedIn = true

        sut.logout(appState: appState)
        await waitForLogout(appState)

        XCTAssertNil(mockKeychainService.accessToken)
        XCTAssertNil(mockKeychainService.refreshToken)
    }

    // MARK: - 회원 탈퇴

    private enum WithdrawalMessage {
        static let completed = "탈퇴가 완료되었어요"
        static let failed = "탈퇴 처리 중 오류가 발생했어요."
    }

    private func makeLoggedInAppState() -> AppState {
        let appState = AppState(sessionAuthService: MockSessionAuthService())
        appState.isLoggedIn = true
        return appState
    }

    // 카카오 회원: 탈퇴 후 연결 끊기, 기기 세션·로컬 인증 정보 정리, 로그인 화면 전환
    func test_withdraw_kakao_deletesAccountAndUnlinks() async {
        mockSessionAuthService.currentProvider = .kakao
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertEqual(mockUserService.deletedAccountAppleCodes, [nil])
        XCTAssertEqual(mockAppleAuthService.authorizationCodeRequestCount, 0)
        XCTAssertEqual(mockKakaoAuthService.unlinkCount, 1)
        XCTAssertEqual(mockSessionAuthService.clearLocalSessionCount, 1)
        XCTAssertNil(mockKeychainService.accessToken)
        XCTAssertEqual(appState.isLoggedIn, false)
        XCTAssertEqual(appState.toastPayload?.message, WithdrawalMessage.completed)
        XCTAssertFalse(sut.isLoading)
    }

    // Apple 회원: 재인증으로 받은 인증 코드를 탈퇴 요청에 전달, 카카오 연결 끊기 없음
    func test_withdraw_apple_sendsAuthorizationCode() async {
        mockSessionAuthService.currentProvider = .apple
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertEqual(mockAppleAuthService.authorizationCodeRequestCount, 1)
        XCTAssertEqual(mockUserService.deletedAccountAppleCodes, ["mock-apple-authorization-code"])
        XCTAssertEqual(mockKakaoAuthService.unlinkCount, 0)
        XCTAssertEqual(mockSessionAuthService.clearLocalSessionCount, 1)
        XCTAssertEqual(appState.isLoggedIn, false)
    }

    // Apple 재인증 취소: 토스트 없이 탈퇴 중단, 로그인 유지
    func test_withdraw_appleReauthCancelled_stopsSilently() async {
        mockSessionAuthService.currentProvider = .apple
        mockAppleAuthService.authorizationCodeResult = .failure(LoginError.cancelled)
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertTrue(mockUserService.deletedAccountAppleCodes.isEmpty)
        XCTAssertNil(sut.toastMessage)
        XCTAssertEqual(appState.isLoggedIn, true)
    }

    // Apple 재인증 실패: 오류 토스트, 탈퇴 요청 없음
    func test_withdraw_appleReauthFailed_showsErrorToast() async {
        mockSessionAuthService.currentProvider = .apple
        mockAppleAuthService.authorizationCodeResult = .failure(LoginError.providerError)
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertTrue(mockUserService.deletedAccountAppleCodes.isEmpty)
        XCTAssertEqual(sut.toastMessage, WithdrawalMessage.failed)
        XCTAssertEqual(appState.isLoggedIn, true)
    }

    // 탈퇴 요청 실패: 오류 토스트, 세션·연결 유지하고 로그인 상태 유지
    func test_withdraw_failure_keepsLoggedIn() async {
        mockSessionAuthService.currentProvider = .kakao
        mockUserService.stubbedError = URLError(.notConnectedToInternet)
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertEqual(sut.toastMessage, WithdrawalMessage.failed)
        XCTAssertEqual(mockKakaoAuthService.unlinkCount, 0)
        XCTAssertEqual(mockSessionAuthService.clearLocalSessionCount, 0)
        XCTAssertNotNil(mockKeychainService.accessToken)
        XCTAssertEqual(appState.isLoggedIn, true)
        XCTAssertFalse(sut.isLoading)
    }
}
