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
    private var mockSessionAuthService: MockSessionAuthService!
    private var mockAppleAuthService: MockAppleAuthService!
    private var mockKakaoAuthService: MockKakaoAuthService!
    private var pendingCreateStore: InMemoryPendingAlbumCreateStore!
    private var mockAnalytics: MockAnalyticsService!
    private var userDefaults: UserDefaults!
    private var sut: MyPageViewModel!

    private static let userDefaultsSuiteName = "MyPageViewModelTests"

    override func setUp() {
        super.setUp()
        mockUserService = MockUserService()
        mockSessionAuthService = MockSessionAuthService()
        mockAppleAuthService = MockAppleAuthService()
        mockKakaoAuthService = MockKakaoAuthService()
        pendingCreateStore = InMemoryPendingAlbumCreateStore()
        mockAnalytics = MockAnalyticsService()
        userDefaults = UserDefaults(suiteName: Self.userDefaultsSuiteName)
        userDefaults.removePersistentDomain(forName: Self.userDefaultsSuiteName)
        sut = makeSUT()
    }

    private func makeSUT() -> MyPageViewModel {
        MyPageViewModel(
            userService: mockUserService,
            sessionAuthService: mockSessionAuthService,
            appleAuthService: mockAppleAuthService,
            kakaoAuthService: mockKakaoAuthService,
            pendingCreateStore: pendingCreateStore,
            analytics: mockAnalytics,
            analyticsCollectionSetting: AnalyticsCollectionSetting(userDefaults: userDefaults)
        )
    }

    override func tearDown() {
        mockUserService = nil
        mockSessionAuthService = nil
        mockAppleAuthService = nil
        mockKakaoAuthService = nil
        pendingCreateStore = nil
        mockAnalytics = nil
        userDefaults.removePersistentDomain(forName: Self.userDefaultsSuiteName)
        userDefaults = nil
        sut = nil
        super.tearDown()
    }

    // 횟수 조회 성공 -> 값 갱신, 실패 -> 오류 안내 없이 이전 값 유지
    func test_loadMusicQuota() async {
        let quota = MusicQuota(dailyLimit: 5, usedCount: 2)
        let updatedQuota = MusicQuota(dailyLimit: 5, usedCount: 3)
        let quotaService = StubMusicQuotaService(quota: nil)
        sut = MyPageViewModel(userService: mockUserService, quotaService: quotaService)

        // 한 번도 조회하지 못함 -> 배지 미표시
        await sut.loadMusicQuota()
        XCTAssertNil(sut.musicQuota)

        quotaService.quota = quota
        await sut.loadMusicQuota()
        XCTAssertEqual(sut.musicQuota, quota)

        quotaService.quota = nil
        await sut.loadMusicQuota()
        XCTAssertEqual(sut.musicQuota, quota)

        quotaService.quota = updatedQuota
        await sut.loadMusicQuota()
        XCTAssertEqual(sut.musicQuota, updatedQuota)
        XCTAssertNil(sut.toastMessage)
    }

    // 문의하기 선택 -> 문의 화면 표시, 접수되면 체크 아이콘으로 안내
    func test_inquiry_presentsAndShowsSentToast() async {
        sut.showInquiry()
        XCTAssertTrue(sut.isInquiryPresented)

        sut.handleInquirySent()
        XCTAssertEqual(sut.toastMessage, "문의가 접수되었어요.")
        XCTAssertEqual(sut.toastIconName, "checkmark.circle")

        sut.showToast("다른 안내")
        XCTAssertEqual(sut.toastIconName, "exclamationmark.circle")
    }

    // 프로필 조회 성공 시 userProfile, albumCount, logCount 정상 설정
    func test_loadProfile_success() async {
        mockSessionAuthService.signedInProvider = .kakao

        await sut.loadProfile()

        XCTAssertEqual(sut.signedInProvider, .kakao)
        XCTAssertNotNil(sut.userProfile)
        XCTAssertEqual(sut.userProfile?.nickname, UserProfile.mock.nickname)
        XCTAssertEqual(sut.userProfile?.email, UserProfile.mock.email)
        XCTAssertEqual(sut.albumCount, UserProfile.mock.albumCount)
        XCTAssertEqual(sut.logCount, UserProfile.mock.albumLogCount)
        XCTAssertNil(sut.toastMessage)
    }

    // 프로필 조회 실패 시 토스트 메시지 표시
    func test_loadProfile_failure_showsToast() async {
        mockUserService.stubbedError = URLError(.notConnectedToInternet)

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

    // MARK: - 사용 통계 수집 설정

    // 저장된 설정이 없으면 수집 켜짐
    func test_analyticsCollection_defaultsToEnabled() async {
        XCTAssertTrue(sut.isAnalyticsCollectionEnabled)
    }

    // 끄기: 바로 적용하고, 앱을 다시 켜도 유지
    func test_setAnalyticsCollectionEnabled_false_appliesAndPersists() async {
        sut.setAnalyticsCollectionEnabled(false)

        XCTAssertFalse(sut.isAnalyticsCollectionEnabled)
        XCTAssertEqual(mockAnalytics.collectionEnabledValues, [false])
        XCTAssertFalse(makeSUT().isAnalyticsCollectionEnabled)
    }

    // 다시 켜기
    func test_setAnalyticsCollectionEnabled_true_afterDisabled() async {
        sut.setAnalyticsCollectionEnabled(false)
        sut.setAnalyticsCollectionEnabled(true)

        XCTAssertEqual(mockAnalytics.collectionEnabledValues, [false, true])
        XCTAssertTrue(makeSUT().isAnalyticsCollectionEnabled)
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

    // 로그아웃: 앨범 생성 요청 기록만 정리하고 분석 식별자는 유지
    func test_logout_clearsPendingCreatesWithoutResettingAnalytics() async {
        pendingCreateStore.insert(10)
        let appState = makeLoggedInAppState()

        sut.logout(appState: appState)
        await waitForLogout(appState)

        XCTAssertTrue(pendingCreateStore.albumIds.isEmpty)
        XCTAssertEqual(mockAnalytics.resetDataCallCount, 0)
    }

    // MARK: - 회원 탈퇴

    // 탈퇴 성공: 앨범 생성 요청 기록·분석 식별자 초기화 후 꺼 둔 수집 설정 유지
    func test_withdraw_success_resetsAnalyticsAndKeepsCollectionSetting() async {
        mockSessionAuthService.currentProvider = .kakao
        pendingCreateStore.insert(10)
        sut.setAnalyticsCollectionEnabled(false)
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertTrue(pendingCreateStore.albumIds.isEmpty)
        XCTAssertEqual(mockAnalytics.resetDataCallCount, 1)
        XCTAssertEqual(mockAnalytics.collectionEnabledValues, [false, false])
        XCTAssertFalse(makeSUT().isAnalyticsCollectionEnabled)
    }

    private enum WithdrawalMessage {
        static let completed = "탈퇴가 완료되었어요"
        static let failed = "탈퇴 처리 중 오류가 발생했어요."
    }

    private func makeLoggedInAppState() -> AppState {
        let appState = AppState(sessionAuthService: MockSessionAuthService())
        appState.isLoggedIn = true
        return appState
    }

    // 카카오 회원: 탈퇴 후 연결 끊기, 기기 세션 정리, 로그인 화면 전환
    func test_withdraw_kakao_deletesAccountAndUnlinks() async {
        mockSessionAuthService.currentProvider = .kakao
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertEqual(mockUserService.deletedAccountAppleCodes, [nil])
        XCTAssertEqual(mockAppleAuthService.authorizationCodeRequestCount, 0)
        XCTAssertEqual(mockKakaoAuthService.unlinkCount, 1)
        XCTAssertEqual(mockSessionAuthService.clearLocalSessionCount, 1)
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
        pendingCreateStore.insert(10)
        let appState = makeLoggedInAppState()

        await sut.performWithdrawal(appState: appState)

        XCTAssertEqual(sut.toastMessage, WithdrawalMessage.failed)
        XCTAssertEqual(mockKakaoAuthService.unlinkCount, 0)
        XCTAssertEqual(mockSessionAuthService.clearLocalSessionCount, 0)
        XCTAssertEqual(mockAnalytics.resetDataCallCount, 0)
        XCTAssertEqual(pendingCreateStore.albumIds, [10])
        XCTAssertEqual(appState.isLoggedIn, true)
        XCTAssertFalse(sut.isLoading)
    }
}
