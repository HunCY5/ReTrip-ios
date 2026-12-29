//
//  LoginView.swift
//  VibeTrip
//
//  Created by CHOI on 2/28/26.
//

import SwiftUI
import AuthenticationServices
import SafariServices

private struct SafariItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct LoginView: View {

    @StateObject private var viewModel = LoginViewModel()
    @EnvironmentObject private var appState: AppState
    @State private var safariItem: SafariItem?

    private enum Constants {
        static let toastBottomPadding: CGFloat = 10
        static let toastAnimationDuration: Double = 3.0
        static let headerTopPadding: CGFloat = 20
        static let headerSpacing: CGFloat = 4
        static let subtitleLetterSpacing: CGFloat = -0.32
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header: Logo + Subtitle
            headerArea
                .padding(.top, Constants.headerTopPadding)
            
            Spacer()
            
            // Buttons
            buttonArea
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // MARK: - Background
            backgroundView
                .ignoresSafeArea()
        }
        // 로딩 오버레이
        .overlay {
            if viewModel.isLoading {
                loadingOverlay
            }
        }
        // 토스트 오버레이
        .overlay(alignment: .bottom) {
            if let toastPayload = appState.toastPayload {
                AppToastView(message: toastPayload.message, systemImageName: toastPayload.systemImageName)
                    .padding(.bottom, Constants.toastBottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Constants.toastAnimationDuration) {
                            withAnimation {
                                appState.consumeToast()
                            }
                        }
                    }
            } else if case .toast(let message) = viewModel.errorState {
                AppToastView(message: message)
                    .padding(.bottom, Constants.toastBottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: viewModel.errorState)
        .animation(.easeInOut(duration: 0.3), value: appState.toastPayload)
        // 타임아웃 팝업 (ExitPopupView)
        .overlay {
            if case .retryPopup(let message) = viewModel.errorState {
                ExitPopupView(
                    title: String(localized: "로그인 지연"),
                    message: message,
                    onCancel: { viewModel.errorState = nil },
                    onConfirm: {
                        viewModel.errorState = nil
                        viewModel.retryLogin()
                    },
                    confirmTitle: String(localized: "다시 시도"),
                    cancelTitle: String(localized: "나중에 하기")
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.errorState)
        // 로그인 성공 -> 메인화면(fullScreenCover)
        .fullScreenCover(isPresented: $viewModel.isLoggedIn) {
            MainTabBarView()
                .environmentObject(appState)
        }
        // 로그인 성공 시 appState 동기화 -> 재로그아웃 정상화 목적
        .onChange(of: viewModel.isLoggedIn) { _, newVal in
            if newVal {
                appState.isLoggedIn = true
            }
        }
        // 로그아웃/탈퇴 시 fullScreenCover 닫기
        .onChange(of: appState.isLoggedIn) { _, newVal in
            if newVal == .some(false) {
                viewModel.isLoggedIn = false
            }
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }
    
    // MARK: - Loading Overlay
    
    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            ProgressView()
                .progressViewStyle(.circular)
                .tint(.white)
                .scaleEffect(1.5)
        }
    }
    
    // MARK: - Background
    private var backgroundView: some View {
        Group {
            if let image = UIImage(named: "Backgrounds/Login") {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            } else {    // LoginViewBG 호출 실패 시
                LinearGradient(
                    colors: [
                        Color(red: 0.15, green: 0.18, blue: 0.35),
                        Color(red: 0.25, green: 0.22, blue: 0.40),
                        Color(red: 0.55, green: 0.35, blue: 0.20),
                        Color(red: 0.85, green: 0.50, blue: 0.15)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
    
    // MARK: - Header(로고 + 텍스트)
    private var headerArea: some View {
        VStack(spacing: Constants.headerSpacing) {
            logoPlaceholder
            subtitleText
        }
    }
    
    // MARK: - Logo Placeholder
    private var logoPlaceholder: some View {
        Image("Logos/Login")
            .resizable()
            .scaledToFit()
            .frame(width: 160, height: 46)
    }
    
    // MARK: - Subtitle
    private var subtitleText: some View {
        Text("여행 사진 한 장으로 시작하는\n이 세상에 하나뿐인 사운드트랙")
            .font(.setPretendard(weight: .semiBold, size: 16))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color("GrayScale/White"))
            .lineSpacing(4)
            .kerning(Constants.subtitleLetterSpacing)
    }
    
    // MARK: - Button Area
    private var buttonArea: some View {
        VStack(spacing: 12) {
            // Kakao Login Button
            Button { viewModel.loginWithKakao() } label: {
                HStack(spacing: 16) {
                    Image("Logos/Kakao")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                        
                    Text("카카오로 계속하기")
                        .font(.setPretendard(weight: .medium, size: 18))
                }
                .foregroundColor(.black.opacity(0.85))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color(red: 254/255, green: 229/255, blue: 0))
                .cornerRadius(8)
            }
            
            // Apple Login Button
            Button {
                viewModel.loginWithApple()
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: "apple.logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)

                    Text("Apple로 계속하기")
                        .font(.setPretendard(weight: .medium, size: 18))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.black)
                .cornerRadius(8)
            }

            // 약관 캡션
            captionView
        }
        .padding(.horizontal, 20)
        .disabled(viewModel.isLoading)  // 로딩 중 전체 버튼 비활성화
    }

    // MARK: - Terms Caption

    private var captionAttributedText: AttributedString {
        let prefix  = AttributedString(String(localized: "회원가입 시 RETRIP 서비스 필수 동의 항목인 \n"))
        var terms   = AttributedString(String(localized: "서비스 이용약관"))
        let and     = AttributedString(String(localized: "과 "))
        var privacy = AttributedString(String(localized: "개인정보처리방침"))
        let suffix  = AttributedString(String(localized: "이 함께 적용됩니다."))
        terms.link = PolicyLink.terms
        terms.underlineStyle = .single
        privacy.link = PolicyLink.privacy
        privacy.underlineStyle = .single
        return prefix + terms + and + privacy + suffix
    }

    private var captionView: some View {
        Text(captionAttributedText)
            .font(.setPretendard(weight: .regular, size: 12))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .lineSpacing(3.6)
            .tint(.white)
            .environment(\.openURL, OpenURLAction { url in
                safariItem = SafariItem(url: url)
                return .handled
            })
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

#if DEBUG
#Preview {
    @Previewable @StateObject var appState = AppState()
    LoginView()
        .environmentObject(appState)
        .onAppear {
            appState.toastPayload = AppToastPayload(message: "로그아웃이 완료되었습니다", systemImageName: nil)
        }
}
#endif
