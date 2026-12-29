//
//  VibeTripApp.swift
//  VibeTrip
//
//  Created by CHOI on 2/28/26.
//

import SwiftUI
import AVFoundation
import FirebaseCore
import FirebaseMessaging
import UserNotifications
import KakaoSDKCommon
import KakaoSDKAuth

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    private enum Constants {
        static let notificationKey = "isNotificationEnabled"
        // Firebase Analytics 내부 디버그 모드 토글 키 -> Xcode 실행/TestFlight 빌드에서 DebugView 활성화
        static let firebaseDebugModeKey = "/google/measurement/debug_mode"
    }

    // FCM 토큰 변경 시 푸시 수신 기기 정보 갱신용
    private lazy var sessionAuthService: SessionAuthServiceProtocol = SupabaseAuthService()

    // appState 설정 전에 수신된 콜백 신호를 버퍼링하기 위한 프로퍼티
    private struct PendingReceivePayload {
        let navigationAction: NotificationNavigationAction?
        let failedAlbumId: Int?
    }
    private var pendingNeedsActiveCheck = false
    private var pendingReceivePayload: PendingReceivePayload? = nil

    weak var appState: AppState? {
        didSet {
            guard let appState else { return }
            if pendingNeedsActiveCheck {
                pendingNeedsActiveCheck = false
                Task { @MainActor in appState.needsActiveCheck = true }
            }
            if let pending = pendingReceivePayload {
                pendingReceivePayload = nil
                Task { @MainActor in
                    appState.needsNotificationRefresh = true
                    appState.pendingNotificationAction = pending.navigationAction
                    if let failedAlbumId = pending.failedAlbumId {
                        appState.fcmFailedAlbumId = failedAlbumId
                    }
                }
            }
        }
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        // 앨범 커버 이미지 반복 다운로드 방지: 메모리 50MB / 디스크 200MB
        URLCache.shared = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024
        )

        // 오디오 세션 기본 카테고리: 타 앱 오디오와 믹싱 허용
        // 배경음악 재생 시점에 .playback으로 전환 + 활성화 -> 앱 실행만으로 타 앱 오디오가 중단되지 않음
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)

        // Firebase 초기화
        // Xcode 실행 / TestFlight 빌드(sandboxReceipt): DebugView 자동 활성화
        // App Store 정식 빌드(receipt): 자동 비활성화
        let isSandboxReceipt = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        UserDefaults.standard.set(isSandboxReceipt, forKey: Constants.firebaseDebugModeKey)

        FirebaseApp.configure()
        // 마이페이지에서 설정한 사용 통계 수집 여부 적용
        FirebaseAnalyticsService().setCollectionEnabled(AnalyticsCollectionSetting().isEnabled)
        UNUserNotificationCenter.current().delegate = self
        // FCM 토큰 발급·변경 수신 -> 푸시 수신 기기 정보 갱신
        Messaging.messaging().delegate = self
        
        // 카카오 SDK 초기화
        KakaoSDK.initSDK(appKey: AppConfig.kakaoAppKey)

        let isNotificationEnabled = UserDefaults.standard.object(forKey: Constants.notificationKey) as? Bool ?? true

        // 사용자 설정이 켜져 있을 때만 푸시 권한 요청 및 APNs 등록
        if isNotificationEnabled {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                guard granted else { return }
                DispatchQueue.main.async {
                    // 알림 토글 on: APNs 원격 알림 등록 요청
                    application.registerForRemoteNotifications()
                }
            }
        } else {
            // 알림 토글 off: 앱 런치 시에도 원격 알림 등록 유지X
            application.unregisterForRemoteNotifications()
        }

        return true
    }

    // APNS 토큰 -> Firebase에 전달
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
    }

    // FCM 토큰 발급·변경 시: 로그인 상태이고 알림 설정이 켜져 있으면 푸시 수신 기기 토큰 갱신
    // - 알림 끄기 후 다시 켜서 새 토큰이 발급된 경우도 여기서 반영
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken, !fcmToken.isEmpty else { return }
        let isNotificationEnabled = UserDefaults.standard.object(forKey: Constants.notificationKey) as? Bool ?? true
        guard isNotificationEnabled else { return }
        let deviceId = UIDevice.current.identifierForVendor?.uuidString ?? ""
        Task { await sessionAuthService.updateDeviceToken(deviceId: deviceId, fcmToken: fcmToken) }
    }

    // 앱 포그라운드 전환 시: 미읽음/FAILED 알림 여부 확인 요청
    func applicationDidBecomeActive(_ application: UIApplication) {
        if let appState {
            Task { @MainActor in appState.needsActiveCheck = true }
        } else {
            pendingNeedsActiveCheck = true
        }
    }

    // 포그라운드 푸시: 인앱 배너 표시 + 알림 목록 갱신 신호
    // FAILED 타입: 앨범 목록 조용히 갱신 신호 추가 전송
    // COMPLETED 타입: FCM 완료 신호 전달 -> MainTabBarView에서 앨범 완료 처리
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let userInfo = notification.request.content.userInfo
        let payload = FCMPayload.decode(from: userInfo)
        let failedAlbumId = Self.firstCreationFailedAlbumId(from: payload)
        Task { @MainActor in
            appState?.needsNotificationRefresh = true
            if payload?.type == "FAILED" {
                appState?.needsSilentAlbumRefresh = true
            }
            if payload?.type == "COMPLETED", let albumId = payload?.data?.albumId {
                appState?.fcmCompletedAlbumId = albumId
            }
            if let failedAlbumId {
                appState?.fcmFailedAlbumId = failedAlbumId
            }
        }
        completionHandler([.banner, .list, .sound, .badge])
    }

    // 백그라운드 및 종료 상태 푸시 탭: payload에 맞는 화면 이동 전달
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        let payload = FCMPayload.decode(from: userInfo)
        let failedAlbumId = Self.firstCreationFailedAlbumId(from: payload)
        let navigationAction = payload?.toNavigationAction()
        if let appState {
            Task { @MainActor in
                appState.needsNotificationRefresh = true
                appState.pendingNotificationAction = navigationAction
                if let failedAlbumId {
                    appState.fcmFailedAlbumId = failedAlbumId
                }
            }
        } else {
            pendingReceivePayload = PendingReceivePayload(
                navigationAction: navigationAction,
                failedAlbumId: failedAlbumId
            )
        }
        completionHandler()
    }

    // MARK: - Failure

    // 처음 생성 실패 푸시의 앨범 ID (재생성 실패는 이전 음악이 남아 제외)
    // 실패 처리·album_create_fail 전송은 MainPageViewModel에서 앨범당 1회 처리
    private static func firstCreationFailedAlbumId(from payload: FCMPayload?) -> Int? {
        guard let payload, payload.isFirstCreationFailure else { return nil }
        return payload.failedAlbumId
    }
}

@main
struct VibeTripApp: App {
    private enum SplashTiming {
        static let minimumDisplay: Double = 1.0
        static let fadeOutDuration: Double = 0.3 // 페이드아웃 속도
    }

    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate

    @StateObject private var appState = AppState()
    @StateObject private var backgroundMusicService = BackgroundMusicService()
    @StateObject private var appUpdateViewModel = AppUpdateViewModel()

    // 강제 업데이트 안내 창
    @State private var appUpdateWindowPresenter = AppUpdateWindowPresenter()

    @State private var showSplash = true
    @State private var splashOpacity = 1.0
    @State private var isDismissingSplash = false
    @State private var minimumSplashElapsed = false

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    switch appState.isLoggedIn {
                    case .none:
                        Color(.systemBackground).ignoresSafeArea()
                    case .some(false):
                        LoginView()
                            .environmentObject(appState)
                            .onOpenURL { url in
                                // 카카오톡 앱 로그인 후 돌아오는 URL 처리 (취소 포함)
                                if AuthApi.isKakaoTalkLoginUrl(url) {
                                    _ = AuthController.handleOpenUrl(url: url)
                                }
                            }
                    case .some(true):
                        MainTabBarView()
                            .environmentObject(appState)
                            .environmentObject(backgroundMusicService)
                    }
                }

                if showSplash {
                    SplashView()
                        .opacity(splashOpacity)
                        .animation(.linear(duration: SplashTiming.fadeOutDuration), value: splashOpacity)
                        .zIndex(1)
                }
            }
            .task {
                // 앱 진입 시 저장된 로그인 세션 유무로 초기 화면 결정
                appState.restoreLoginState()
                delegate.appState = appState
            }
            .task {
                try? await Task.sleep(for: .seconds(SplashTiming.minimumDisplay))
                minimumSplashElapsed = true
            }
            // 앱 실행·포그라운드 진입 시 최소 지원 버전 확인
            .task { await checkMinimumVersion() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                Task { await checkMinimumVersion() }
            }
            .onChange(of: minimumSplashElapsed) { _, _ in dismissSplashIfReady() }
            .onChange(of: appState.isLoggedIn) { _, _ in dismissSplashIfReady() }
        }
    }

    // 최소 지원 버전 확인 후 안내 창을 결과에 맞춤
    // - 화면이 다시 만들어지거나 표시에 실패해도 다음 확인 때 다시 표시
    private func checkMinimumVersion() async {
        await appUpdateViewModel.checkMinimumVersion()
        if appUpdateViewModel.isUpdateRequired {
            appUpdateWindowPresenter.show()
        } else {
            appUpdateWindowPresenter.hide()
        }
    }

    private func dismissSplashIfReady() {
        guard showSplash, !isDismissingSplash, minimumSplashElapsed, appState.isLoggedIn != nil else { return }
        isDismissingSplash = true

        splashOpacity = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + SplashTiming.fadeOutDuration) {
            showSplash = false
        }
    }
}
