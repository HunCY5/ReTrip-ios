//
//  MyPageView.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import SwiftUI
import SafariServices

// MARK: - Safari 시트 아이템 래퍼

private struct SafariItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - MyPageView

struct MyPageView: View {
    
    @StateObject private var viewModel = MyPageViewModel()
    @EnvironmentObject private var appState: AppState
    @Environment(\.scenePhase) private var scenePhase

    // 고객지원 링크: Safari 시트
    @State private var safariItem: SafariItem?
    
    private enum Constants {
        static let avatarSize: CGFloat = 120
        static let quotaBadgeTopPadding: CGFloat = 4
        static let avatarBackgroundColor = Color(red: 0.92, green: 0.92, blue: 0.98)
        static let avatarSymbolColor = Color(red: 0.67, green: 0.68, blue: 0.93)
        static let headerHeight: CGFloat = 44
        static let tabBarHeight: CGFloat = 60
        static let rowHeight: CGFloat = 48
        static let toastBottomPadding: CGFloat = tabBarHeight + 16
        static let toastAnimationDuration: Double = 3.0
        static let statCardCornerRadius: CGFloat = 12
        static let statCardSpacing: CGFloat = 10
        static let settingsGroupSpacing: CGFloat = 16
        static let settingsTopPadding: CGFloat = 40
        static let sectionHeaderBottomPadding: CGFloat = 10
        static let contentBottomPadding: CGFloat = tabBarHeight + 52
    }
    
    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(spacing: 0) {
                        profileSection
                        statsSection
                        VStack(spacing: Constants.settingsGroupSpacing) {
                            settingsSection
                            supportSection
                            accountSection
                        }
                        .padding(.top, Constants.settingsTopPadding)
                        .padding(.bottom, Constants.contentBottomPadding)
                    }
                }
                .background(Color.white)
                .safeAreaInset(edge: .top) { headerSpacer }

                AppNavigationBar(largeTitle: "마이페이지", style: .blurAlways)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(edges: [.top, .bottom])

            // 화면 하단 피드백 토스트
            if let message = viewModel.toastMessage {
                AppToastView(message: message, systemImageName: viewModel.toastIconName)
                    .padding(.bottom, Constants.toastBottomPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Constants.toastAnimationDuration) {
                            withAnimation { viewModel.consumeToast() }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: viewModel.toastMessage)
        .onAppear {
            Task {
                await viewModel.syncNotificationStatus()
                await viewModel.loadProfile()
            }
            Task { await viewModel.loadMusicQuota() }
        }
        // 설정에서 알림 권한 변경 후 앱 복귀 시 토글 상태 재동기화
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task { await viewModel.syncNotificationStatus() }
            // 자정이 지났거나 다른 기기에서 사용한 횟수 반영
            Task { await viewModel.loadMusicQuota() }
        }
        .overlay {
            // 회원탈퇴 확인 팝업
            if viewModel.isWithdrawalAlertPresented {
                ExitPopupView(
                    title: "리트립을 떠나시겠어요?",
                    message: "탈퇴하면 모든 여행 기록이\n바로 삭제되며 복구할 수 없어요.",
                    onCancel: {
                        viewModel.isWithdrawalAlertPresented = false
                    },
                    onConfirm: {
                        viewModel.isWithdrawalAlertPresented = false
                        viewModel.withdraw(appState: appState)
                    },
                    confirmTitle: "탈퇴하기"
                )
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isWithdrawalAlertPresented)
        // 문의 작성 화면
        .fullScreenCover(isPresented: $viewModel.isInquiryPresented) {
            InquiryView(
                memberEmail: viewModel.userProfile?.email,
                onSent: { viewModel.handleInquirySent() }
            )
        }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
                .ignoresSafeArea()
        }
    }

    private var headerSpacer: some View {
        Color.clear.frame(height: safeTop + Constants.headerHeight)
    }

    private var safeTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }
    
    // MARK: - 프로필 섹션
    
    private var profileSection: some View {
        VStack(spacing: 16) {
            avatarView
            VStack(spacing: 8) {
                Text(viewModel.userProfile?.nickname ?? "-")
                    .font(Font.setPretendard(weight: .semiBold, size: 18))
                    .foregroundStyle(Color.text)
                if let email = viewModel.userProfile?.email {
                    Text(email)
                        .font(Font.setPretendard(weight: .regular, size: 14))
                        .foregroundStyle(Color("GrayScale/400"))
                }
                if let quota = viewModel.musicQuota {
                    MusicQuotaBadge(quota: quota)
                        .padding(.top, Constants.quotaBadgeTopPadding)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
    }
    
    private var avatarView: some View {
        Group {
            if let urlString = viewModel.userProfile?.profileImageUrl,
               let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    defaultAvatarImage
                }
            } else {
                defaultAvatarImage
            }
        }
        .frame(width: Constants.avatarSize, height: Constants.avatarSize)
        .clipShape(Circle())
    }
    
    // 기본 프로필 이미지 Placeholder
    private var defaultAvatarImage: some View {
        Circle()
            .fill(Constants.avatarBackgroundColor)
            .overlay {
                Image(systemName: "camera")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 20)
                    .foregroundStyle(Constants.avatarSymbolColor)
            }
    }
    
    // MARK: - 통계 섹션
    
    private var statsSection: some View {
        HStack(spacing: Constants.statCardSpacing) {
            statCard(count: viewModel.albumCount, label: "내가 만든 앨범 수")
            statCard(count: viewModel.logCount, label: "내가 기록한 로그 수")
        }
        .padding(.horizontal, 20)
    }
    
    // 통계 카드 공통 UI
    private func statCard(count: Int, label: String) -> some View {
        VStack(spacing: 6) {
            Text("\(count)")
                .font(Font.setPretendard(weight: .semiBold, size: 22))
                .foregroundStyle(Color("appPrimary/500"))
            Text(label)
                .font(Font.setPretendard(weight: .medium, size: 12))
                .foregroundStyle(Color("GrayScale/400"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(
            // 통계카드배경 -> buttonTextField shadow
            RoundedRectangle(cornerRadius: Constants.statCardCornerRadius)
                .fill(Color.white)
                .appShadow(.buttonTextField)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Constants.statCardCornerRadius)
                .stroke(Color("appPrimary/50"), lineWidth: 1)
        )
    }
    
    // MARK: - 앱 설정 섹션
    
    private var settingsSection: some View {
        VStack(spacing: 0) {
            sectionHeader("앱 설정")
            // 알림 설정 Toggle
            toggleRow(
                title: "알림 설정",
                isOn: Binding(
                    get: { viewModel.isNotificationEnabled },
                    set: { viewModel.setNotificationEnabled($0) }
                )
            )
            // 사용 통계 수집 Toggle
            toggleRow(
                title: "사용 통계 수집",
                isOn: Binding(
                    get: { viewModel.isAnalyticsCollectionEnabled },
                    set: { viewModel.setAnalyticsCollectionEnabled($0) }
                )
            )
            
            // 앱 버전
            HStack {
                Text("앱 버전")
                    .font(Font.setPretendard(weight: .semiBold, size: 16))
                    .foregroundStyle(Color.black)
                Spacer()
                Text(viewModel.appVersion)
                    .font(Font.setPretendard(weight: .semiBold, size: 16))
                    .foregroundStyle(Color.black)
            }
            .frame(height: Constants.rowHeight)
            .padding(.horizontal, 20)
        }
    }
    
    // MARK: - 고객지원 섹션
    
    private var supportSection: some View {
        VStack(spacing: 0) {
            sectionHeader("고객지원")
            menuRow(title: "이용약관") {
                safariItem = SafariItem(url: PolicyLink.terms)
            }
            menuRow(title: "개인정보 처리방침") {
                safariItem = SafariItem(url: PolicyLink.privacy)
            }
            menuRow(title: "오픈소스 라이센스") {
                safariItem = SafariItem(url: PolicyLink.openSource)
            }
            menuRow(title: "문의하기") {
                viewModel.showInquiry()
            }
            .frame(height: Constants.rowHeight)
        }
    }
    
    // MARK: - 계정관리 섹션
    
    private var accountSection: some View {
        VStack(spacing: 0) {
            sectionHeader("계정관리")
            Button {
                viewModel.logout(appState: appState)
            } label: {
                HStack {
                    Text("로그아웃")
                        .font(Font.setPretendard(weight: .semiBold, size: 16))
                        .foregroundStyle(Color.text)
                    Spacer()
                }
                .frame(height: Constants.rowHeight)
                .padding(.horizontal, 20)
            }
            .buttonStyle(.plain)
            
            Button {
                viewModel.isWithdrawalAlertPresented = true
            } label: {
                HStack {
                    Text("회원탈퇴")
                        .font(Font.setPretendard(weight: .semiBold, size: 16))
                        .foregroundStyle(Color(.text))
                    Spacer()
                }
                .frame(height: Constants.rowHeight)
                .padding(.horizontal, 20)
            }
            .buttonStyle(.plain)
        }
    }
    
    // MARK: - 공통 컴포넌트
    
    // 섹션 타이틀 공통 스타일
    private func sectionHeader(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(Font.setPretendard(weight: .semiBold, size: 14))
                .foregroundStyle(Color("GrayScale/400"))
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.bottom, Constants.sectionHeaderBottomPadding)
    }
    
    // 앱 설정 토글 공통 행
    private func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(Font.setPretendard(weight: .semiBold, size: 16))
                .foregroundStyle(Color.black)
            Spacer()
            Toggle(title, isOn: isOn)
                .tint(Color("appPrimary/500"))
                .labelsHidden()
        }
        .frame(height: Constants.rowHeight)
        .padding(.horizontal, 20)
    }

    // 고객지원 메뉴 공통 행
    private func menuRow(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(Font.setPretendard(weight: .semiBold, size: 16))
                    .foregroundStyle(Color.black)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.text)
            }
            .frame(height: Constants.rowHeight)
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - SafariView

private struct SafariView: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - Preview

#Preview {
    MyPageView()
        .environmentObject({
            let state = AppState()
            state.isLoggedIn = true
            return state
        }())
}
