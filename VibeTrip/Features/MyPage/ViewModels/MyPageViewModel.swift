//
//  MyPageViewModel.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import Foundation
import Combine
import UIKit
import UserNotifications
import FirebaseMessaging

@MainActor final class MyPageViewModel: ObservableObject {
    
    // MARK: - Published
    
    @Published private(set) var userProfile: UserProfile?
    // 로그인한 소셜 계정 (알 수 없으면 nil -> 아이콘 미표시)
    @Published private(set) var signedInProvider: LoginProvider?
    @Published private(set) var albumCount: Int = 0
    @Published private(set) var logCount: Int = 0
    // 오늘 음악 생성 횟수 (한 번도 조회하지 못했으면 nil -> 배지 미표시)
    @Published private(set) var musicQuota: MusicQuota?
    @Published private(set) var isNotificationEnabled: Bool
    @Published private(set) var isAnalyticsCollectionEnabled: Bool
    @Published var isWithdrawalAlertPresented: Bool = false
    @Published var isInquiryPresented: Bool = false
    @Published private(set) var toastMessage: String?
    @Published private(set) var toastIconName: String = ToastIcon.notice
    @Published private(set) var isLoading: Bool = false
    
    // MARK: - Properties
    
    let appVersion: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"
    
    // MARK: - Private

    private let userService: UserServiceProtocol
    private let quotaService: MusicQuotaServiceProtocol
    private let sessionAuthService: SessionAuthServiceProtocol
    // 탈퇴 시 Apple 재인증·카카오 연결 끊기
    private let appleAuthService: AppleAuthServiceProtocol
    private let kakaoAuthService: KakaoAuthServiceProtocol
    // 로그아웃·탈퇴 시 이전 회원의 앨범 생성 요청 기록 정리
    private let pendingCreateStore: PendingAlbumCreateStoreProtocol
    private let analytics: AnalyticsServiceProtocol
    private let analyticsCollectionSetting: AnalyticsCollectionSetting
    private var pendingNotificationEnable = false
    
    private enum Constants {
        static let notificationKey = "isNotificationEnabled"
    }

    private enum ToastIcon {
        static let notice = "exclamationmark.circle"
        static let success = "checkmark.circle"
    }
    
    // MARK: - Init

    // nonisolated: SwiftUI @StateObject가 nonisolated context에서 생성 가능하도록
    nonisolated init(
        userService: UserServiceProtocol = UserService(),
        quotaService: MusicQuotaServiceProtocol = MusicQuotaService(),
        sessionAuthService: SessionAuthServiceProtocol = SupabaseAuthService(),
        appleAuthService: AppleAuthServiceProtocol = AppleAuthService(),
        kakaoAuthService: KakaoAuthServiceProtocol = KakaoAuthService(),
        pendingCreateStore: PendingAlbumCreateStoreProtocol = PendingAlbumCreateStore(),
        analytics: AnalyticsServiceProtocol = FirebaseAnalyticsService(),
        analyticsCollectionSetting: AnalyticsCollectionSetting = AnalyticsCollectionSetting()
    ) {
        self.userService = userService
        self.quotaService = quotaService
        self.sessionAuthService = sessionAuthService
        self.appleAuthService = appleAuthService
        self.kakaoAuthService = kakaoAuthService
        self.pendingCreateStore = pendingCreateStore
        self.analytics = analytics
        self.analyticsCollectionSetting = analyticsCollectionSetting
        // @Published backing store 직접 초기화: nonisolated context에서 @MainActor 프로퍼티 세팅 우회
        let enabled = UserDefaults.standard.object(forKey: "isNotificationEnabled") as? Bool ?? true
        self._isNotificationEnabled = Published(initialValue: enabled)
        self._isAnalyticsCollectionEnabled = Published(initialValue: analyticsCollectionSetting.isEnabled)
    }
    
    // MARK: - Methods
    
    func loadProfile() async {
        signedInProvider = sessionAuthService.signedInProvider
        isLoading = true
        defer { isLoading = false }
        do {
            // 현재 사용자 프로필 조회
            let profile = try await userService.fetchProfile()
            userProfile = profile
            albumCount = profile.albumCount
            logCount = profile.albumLogCount
        } catch {
            showToast("프로필을 불러오지 못했어요.")
        }
    }

    // 오늘 음악 생성 횟수 조회
    // - 실패하면 오류 안내 없이 이전 횟수 유지 (잠깐의 네트워크 오류로 보이던 배지가 사라지지 않도록)
    func loadMusicQuota() async {
        guard let quota = try? await quotaService.fetchQuota() else { return }
        musicQuota = quota
    }

    // 실제 시스템 권한 상태와 토글 동기화
    // 시스템에서 권한이 거부된 경우 토글을 off로 보정
    func syncNotificationStatus() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch status {
        case .denied, .notDetermined:
            // 시스템 권한 없음: 토글이 on이면 off로 보정
            if isNotificationEnabled { persistNotificationEnabled(false) }
        case .authorized, .provisional, .ephemeral:
            // 설정 앱에서 권한을 허용하고 복귀한 경우: 토글을 on으로 전환
            if pendingNotificationEnable {
                pendingNotificationEnable = false
                UIApplication.shared.registerForRemoteNotifications()
                persistNotificationEnabled(true)
            }
        @unknown default:
            break
        }
    }

    func setNotificationEnabled(_ isEnabled: Bool) {
        Task {
            if isEnabled {
                // 토글 on: 권한 상태 확인
                await enableNotifications()
            } else {
                // 토글 off: 원격 알림 등록 해제
                disableNotifications()
            }
        }
    }
    
    // 사용 통계 수집 켜기/끄기: 바로 적용하고 앱을 다시 켜도 유지
    func setAnalyticsCollectionEnabled(_ isEnabled: Bool) {
        isAnalyticsCollectionEnabled = isEnabled
        analyticsCollectionSetting.save(isEnabled)
        analytics.setCollectionEnabled(isEnabled)
    }

    func logout(appState: AppState) {
        Task {
            isLoading = true
            defer { isLoading = false }
            // Supabase 세션 종료(기기 푸시 등록 해제 포함)
            let deviceId = UIDevice.current.identifierForVendor?.uuidString ?? ""
            await sessionAuthService.signOut(deviceId: deviceId)
            pendingCreateStore.removeAll()
            // 로그인 화면으로 복귀
            appState.showToast(message: "로그아웃이 완료되었습니다", systemImageName: "checkmark.circle")
            appState.isLoggedIn = false
        }
    }
    
    func withdraw(appState: AppState) {
        Task { await performWithdrawal(appState: appState) }
    }

    // 탈퇴 처리
    // 1. Apple 로그인 회원: 재인증으로 토큰 해지용 인증 코드 받기 (취소 시 토스트 없이 중단)
    // 2. 서버 탈퇴 (Apple 토큰 해지 → 저장 파일·회원 데이터·인증 계정 삭제)
    // 3. 카카오 회원: 연결 끊기 → 기기 세션 정리 후 로그인 화면 복귀
    func performWithdrawal(appState: AppState) async {
        let provider = sessionAuthService.currentProvider
        var appleAuthorizationCode: String?
        if provider == .apple {
            do {
                appleAuthorizationCode = try await appleAuthService.requestAuthorizationCode()
            } catch LoginError.cancelled {
                return
            } catch {
                showToast("탈퇴 처리 중 오류가 발생했어요.")
                return
            }
        }

        isLoading = true
        defer { isLoading = false }
        do {
            // 서버 탈퇴 후 기기 세션 정리
            try await userService.deleteAccount(appleAuthorizationCode: appleAuthorizationCode)
        } catch {
            showToast("탈퇴 처리 중 오류가 발생했어요.")
            return
        }

        if provider == .kakao {
            await kakaoAuthService.unlink()
        }
        await sessionAuthService.clearLocalSession()
        pendingCreateStore.removeAll()
        // 탈퇴 전 기록과 이어지지 않도록 분석 식별자 초기화 후 수집 설정 다시 적용
        analytics.resetData()
        analytics.setCollectionEnabled(analyticsCollectionSetting.isEnabled)
        appState.showToast(message: "탈퇴가 완료되었어요", systemImageName: "checkmark.circle")
        appState.isLoggedIn = false
    }
    
    func showInquiry() {
        isInquiryPresented = true
    }
    
    // 문의 전송 성공 시 접수 안내
    func handleInquirySent() {
        showToast("문의가 접수되었어요.", iconName: ToastIcon.success)
    }
    
    func showToast(_ message: String) {
        showToast(message, iconName: ToastIcon.notice)
    }
    
    private func showToast(_ message: String, iconName: String) {
        toastIconName = iconName
        toastMessage = message
    }
    
    func consumeToast() {
        toastMessage = nil
    }

    private func enableNotifications() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            // 이미 권한 O: APNs 등록만 다시 보장
            UIApplication.shared.registerForRemoteNotifications()
            persistNotificationEnabled(true)

        case .notDetermined:
            // 최초 1회: 시스템 권한 팝업 띄움
            let granted = await requestNotificationAuthorization()
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
                persistNotificationEnabled(true)
            } else {
                persistNotificationEnabled(false)
                showToast("알림 권한이 허용되지 않았어요.")
            }

        case .denied:
            pendingNotificationEnable = true
            openNotificationSettings()
            persistNotificationEnabled(false)

        @unknown default:
            persistNotificationEnabled(false)
            showToast("알림 설정을 변경하지 못했어요.")
        }
    }

    private func disableNotifications() {
        // APNs 등록 해제
        UIApplication.shared.unregisterForRemoteNotifications()
        // FCM 토큰 무효화: 서버에서 더 이상 이 기기로 알림 전송 불가
        Messaging.messaging().deleteToken { _ in }
        persistNotificationEnabled(false)
    }

    func openNotificationSettings() {
        guard let url = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func persistNotificationEnabled(_ isEnabled: Bool) {
        isNotificationEnabled = isEnabled
        UserDefaults.standard.set(isEnabled, forKey: Constants.notificationKey)
    }

    private func requestNotificationAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }
}
