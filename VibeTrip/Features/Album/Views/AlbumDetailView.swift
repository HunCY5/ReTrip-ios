//
//  AlbumDetailView.swift
//  VibeTrip
//
//  Created by CHOI on 3/26/26.
//

import SwiftUI
import Combine

// MARK: - AlbumDetailView
// contentState에 따라 스크롤 활성화 여부 분기

struct AlbumDetailView: View {

    private let displayModel: AlbumDetailDisplayModel
    private let onBackTap: () -> Void
    private let onWriteLogTap: () -> Void
    private let onEditAlbumTap: () -> Void
    private let onEditSaved: (EditAlbumSaveOutcome) -> Void
    private let onDeleteAlbumTap: () -> Void
    // album_open 이벤트 source 파라미터 (재방문 분석에서 진입 경로 구분에 사용)
    private let source: AnalyticsSource

    @Environment(\.analytics) private var analytics
    
    @StateObject private var logViewModel: AlbumDetailViewModel
    
    // 앨범 옵션 팝업 표시 여부
    @State private var isAlbumMenuVisible: Bool = false
    
    // 신고 바텀시트 표시 여부
    @State private var isReportSheetPresented: Bool = false
    
    // 앨범 삭제 실패 토스트 표시 여부
    @State private var isDeleteAlbumToastVisible: Bool = false
    
    // 로그 삭제 실패 토스트 표시 여부
    @State private var isDeleteLogToastVisible: Bool = false
    
    // 저장공간 부족 토스트 표시 여부
    @State private var isStorageFullToastVisible: Bool = false
    
    // 신고 결과 토스트 표시 여부
    @State private var isReportToastVisible: Bool = false
    @State private var reportToastTask: Task<Void, Never>? = nil
    
    // 음악 공유 시트 표시 여부
    @State private var downloadedMusicURL: URL? = nil
    
    // 로그 작성/수정 화면 전환 상태 (nil: 미표시)
    @State private var logPresentation: LogPresentationState? = nil
    
    // 앨범 수정 화면 표시 여부
    @State private var isEditPresented: Bool = false
    
    // 실제 저장 완료 정보 (nil 이면 저장 없이 dismiss): onDismiss 재조회 + 이미지 영역 스켈레톤 처리에 사용
    @State private var pendingSavedInfo: SavedLogInfo? = nil
    
    @EnvironmentObject private var musicService: BackgroundMusicService
    @EnvironmentObject private var appState: AppState
    
    // UIScrollView KVO로 감지한 contentOffset.y (스크롤 이벤트와 동일 사이클 반영)
    @State private var scrollContentOffset: CGFloat = 0
    @State private var observedScrollView: UIScrollView?
    
    // 타이틀 텍스트의 초기 global Y (스크롤 = 0 기준, 1회만 측정)
    @State private var titleContentY: CGFloat = .greatestFiniteMagnitude
    
    // 액션 버튼 섹션의 초기 global Y (스크롤 = 0 기준, 1회만 측정)
    @State private var actionButtonsY: CGFloat = .greatestFiniteMagnitude
    @State private var albumTitle: String
    @State private var albumDestination: String
    @State private var albumDateText: String
    @State private var albumCoverImageUrl: URL?
    private let isActionButtonsOverlayEnabled: Bool = false

    // 음악 청취 추적용 상태
    // 2초 이상 청취 시 music_play 전송
    // 자동 재생·재생 버튼 재생을 각각 상세 진입당 1회 전송
    @State private var currentPlayType: AnalyticsPlayType = .auto
    @State private var loggedPlayTypes: Set<AnalyticsPlayType> = []
    @State private var musicPlayTask: Task<Void, Never>? = nil
    private let musicPlayThresholdSeconds: UInt64 = 2_000_000_000
    
    //최상단 이동 버튼 표시 -> 블러 네비게이션 바 전환 시
    private var showScrollToTop: Bool { overlayOpacity < 1 }
    
    // MARK: - Init
    
    init(
        displayModel: AlbumDetailDisplayModel,
        source: AnalyticsSource = .mainList,
        onBackTap: @escaping () -> Void = {},
        onWriteLogTap: @escaping () -> Void = {},
        onEditAlbumTap: @escaping () -> Void = {},
        onEditSaved: @escaping (EditAlbumSaveOutcome) -> Void = { _ in },
        onDeleteAlbumTap: @escaping () -> Void = {}
    ) {
        self.displayModel = displayModel
        self.source = source
        self.onBackTap = onBackTap
        self.onWriteLogTap = onWriteLogTap
        self.onEditAlbumTap = onEditAlbumTap
        self.onEditSaved = onEditSaved
        self.onDeleteAlbumTap = onDeleteAlbumTap
        _logViewModel = StateObject(wrappedValue: AlbumDetailViewModel(albumId: String(displayModel.albumId)))
        _albumTitle = State(initialValue: displayModel.title)
        _albumDestination = State(initialValue: displayModel.destination)
        _albumDateText = State(initialValue: displayModel.dateText)
        _albumCoverImageUrl = State(initialValue: displayModel.coverImageUrl)
    }
    
    // MARK: - Body
    
    var body: some View {
        
        ZStack(alignment: .topTrailing) {
            
            // ScrollView: empty -> scrollDisabled, hasLogs -> 스크롤 활성화
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 최상단 이동 앵커 + KVO 기반 스크롤 offset 감지
                        Color.clear
                            .frame(height: 0)
                            .id("scrollTop")
                        ScrollOffsetObserver(
                            contentOffset: $scrollContentOffset,
                            onScrollViewResolved: { scrollView in
                                observedScrollView = scrollView
                            }
                        )
                        .frame(height: 0)
                        
                        coverImageSection
                        actionButtonsSection
                        contentSection(proxy: proxy)
                    }
                    // 카드의 콘텐츠 기준 위치 측정용 좌표계 -> 가림 판단
                    .coordinateSpace(.named(albumDetailScrollSpace))
                }
                // 플로팅 버튼 영역만큼 하단을 비워 콘텐츠가 버튼 위에 위치
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: Constants.floatingButtonSafeInset)
                }
                .scrollDisabled(logViewModel.logs.isEmpty)
                .ignoresSafeArea(edges: .top)
                .background(Color.white.ignoresSafeArea())
                .overlay(alignment: .bottomTrailing) {
                    scrollToTopButton {
                        scrollToTop(using: proxy)
                    }
                }
            }
            
            // 블러 네비게이션 바 -> 커버 이미지 지날 때 사용
            AppNavigationBar(
                title: albumTitle,
                style: .blurTransition(scrollOffset: titleNavOffset),
                onBackTap: onBackTap
            ) {
                Button(action: showAlbumMenu) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: Constants.navIconSize, weight: .semibold))
                        .foregroundStyle(Color.text)
                        .frame(width: Constants.navTouchTargetSize, height: Constants.navTouchTargetSize)
                }
            }
            .opacity(1 - overlayOpacity)
            .allowsHitTesting(!isOverlayActive)
            
            // 투명 네비게이션 바
            AlbumDetailNavigationOverlay(
                onBackTap: onBackTap,
                onMoreTap: showAlbumMenu
            )
            .opacity(overlayOpacity)
            .allowsHitTesting(isOverlayActive)
            
            // 액션 버튼 오버레이 (스크롤 추적 → 네비게이션 바 하단 고정)
            if isActionButtonsOverlayEnabled {
                actionButtonsOverlay
            }
            
            // 앨범 옵션 팝업
            if isAlbumMenuVisible {
                albumMenuOverlay
            }
            
            // 앨범 삭제 확인 팝업
            if logViewModel.showDeleteConfirm {
                ExitPopupView(
                    title: "앨범을 삭제 하시겠어요?",
                    message: "삭제된 앨범은 다시 복구할 수 없습니다.",
                    onCancel: { logViewModel.dismissDeleteConfirm() },
                    onConfirm: { Task { await logViewModel.confirmDeleteAlbum() } }
                )
            }
            
            // 로그 삭제 확인 팝업
            if logViewModel.showDeleteLogConfirm {
                ExitPopupView(
                    title: "로그를 삭제하시겠어요?",
                    message: "삭제된 로그는 다시 복구할 수 없습니다.",
                    onCancel: { logViewModel.dismissDeleteLogConfirm() },
                    onConfirm: { Task { await logViewModel.confirmDeleteLog() } }
                )
            }
            
            // 앨범 삭제 실패 토스트
            if isDeleteAlbumToastVisible, let message = logViewModel.deleteAlbumToastMessage {
                VStack {
                    Spacer()
                    AppToastView(message: message)
                        .padding(.bottom, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            
            // 로그 삭제 실패 토스트
            if isDeleteLogToastVisible, let message = logViewModel.deleteLogToastMessage {
                VStack {
                    Spacer()
                    AppToastView(message: message)
                        .padding(.bottom, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            
            // 저장공간 부족 토스트
            if isStorageFullToastVisible {
                VStack {
                    Spacer()
                    AppToastView(message: "저장공간이 부족해요.")
                        .padding(.bottom, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            
            // 신고 결과 토스트
            if isReportToastVisible, let result = logViewModel.reportResult {
                VStack {
                    Spacer()
                    AppToastView(message: result.message, systemImageName: result.iconName)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: isDeleteAlbumToastVisible)
        .animation(.easeInOut(duration: 0.2), value: isDeleteLogToastVisible)
        .animation(.easeInOut(duration: 0.2), value: isStorageFullToastVisible)
        .animation(.easeInOut(duration: 0.2), value: isReportToastVisible)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $logPresentation, onDismiss: {
            // 목록 재조회 + 이미지 영역 스켈레톤 처리: 저장이 발생한 경우만
            if let info = pendingSavedInfo {
                Task { await logViewModel.refreshAfterSave(info: info) }
                // 메인 페이지 앨범 카드 미리보기 썸네일 갱신
                appState.needsAlbumRefresh = true
            }
            pendingSavedInfo = nil
        }) { state in
            switch state {
            case .create:
                AlbumLogView(albumId: String(displayModel.albumId), mode: .create) { info in pendingSavedInfo = info }
                    .environmentObject(musicService)
            case .edit(let entry):
                AlbumLogView(albumId: String(displayModel.albumId), mode: .edit(entry)) { info in pendingSavedInfo = info }
                    .environmentObject(musicService)
            }
        }
        // 신고 바텀시트
        .sheet(isPresented: $isReportSheetPresented) {
            ReportBottomSheetView(isPresented: $isReportSheetPresented) { reason in
                isReportSheetPresented = false
                Task { await logViewModel.reportMusic(reason: reason) }
            }
            .presentationDetents([.height(286)])
            .presentationDragIndicator(.hidden)
        }
        .task {
            async let logs: () = logViewModel.loadInitialLogs()
            async let music: () = logViewModel.loadMusicUrl()
            _ = await (logs, music)
        }
        // 앨범 삭제 실패 시 토스트 표시
        .onChange(of: logViewModel.deleteAlbumToastMessage) { _, message in
            guard message != nil else { return }
            showDeleteAlbumToast()
        }
        // 로그 삭제 실패 시 토스트 표시
        .onChange(of: logViewModel.deleteLogToastMessage) { _, message in
            guard message != nil else { return }
            showDeleteLogToast()
        }
        // 신고 저장이 끝나면 결과 토스트 표시
        .onChange(of: logViewModel.reportResult) { _, result in
            guard result != nil else { return }
            showReportToast()
        }
        // 삭제 성공 시: fullScreenCover 닫기
        .onChange(of: logViewModel.didDeleteAlbum) { _, didDelete in
            if didDelete { onDeleteAlbumTap() }
        }
        // 음악 다운로드 완료 시 공유 시트 표시
        .onChange(of: logViewModel.downloadedMusicFileURL) { _, url in
            guard url != nil else { return }
            downloadedMusicURL = url
        }
        // 저장공간 부족 시 토스트 표시
        .onChange(of: logViewModel.isStorageFull) { _, isFull in
            guard isFull else { return }
            showStorageFullToast()
        }
        // 공유 시트
        .sheet(
            isPresented: Binding(
                get: { downloadedMusicURL != nil },
                set: { if !$0 { downloadedMusicURL = nil; logViewModel.clearDownloadedMusicFile() } }
            )
        ) {
            if let url = downloadedMusicURL {
                ActivityViewController(activityItems: [url])
                    .presentationDetents([.medium])
                    .presentationDragIndicator(.visible)
            }
        }
        // 음악 준비 완료 시 자동 재생
        .onChange(of: logViewModel.isMusicUrlReady) { _, isReady in
            guard isReady, let url = logViewModel.musicUrl else { return }
            currentPlayType = .auto
            musicService.play(url: url)
        }
        // 재생 상태 변화 추적: 2초 이상 연속 재생 시 music_play 전송
        .onChange(of: musicService.isPlaying) { _, isPlaying in
            handlePlayingStateChange(isPlaying: isPlaying)
        }
        // 상세 페이지 닫힐 때 음악 정지 + 초기화
        .onDisappear {
            guard logPresentation == nil, !isEditPresented else { return } // 로그/수정 페이지 전환 시 음악 정지 방지
            musicService.stop()
            // 음악 청취 추적도 같은 조건으로 초기화 (로그/수정 전환 시에는 유지)
            resetMusicPlayTracking()
        }
        // 앨범 수정 화면
        .fullScreenCover(isPresented: $isEditPresented) {
            EditAlbumView(
                albumId: displayModel.albumId,
                onExit: { isEditPresented = false },
                onSaved: { outcome in
                    isEditPresented = false
                    if case .metadataUpdated = outcome {
                        // 재생성 없이 메타데이터만 수정된 경우 상세 헤더를 즉시 반영
                        Task { await reloadAlbumHeader() }
                        // 메인 카드 텍스트/썸네일 동기화를 위해 새로고침 신호 전달
                        appState.needsAlbumRefresh = true
                        onEditSaved(outcome)
                    } else {
                        // .regenerated: EditAlbumView dismiss 애니메이션 완료 후 AlbumDetailView dismiss
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                            onEditSaved(outcome)
                        }
                    }
                }
            )
        }
        // 앨범 상세 화면 진입 추적
        .trackScreen("AlbumDetail")
        // 앨범 상세 진입 이벤트 (재방문 분석용, source로 진입 경로 구분)
        .onAppear {
            analytics.log(.albumOpen, parameters: [.source: source.rawValue])
        }
    }
}

// MARK: - Subviews

private extension AlbumDetailView {
    
    // MARK: - 블러 네비게이션 바
    
    // 디바이스 safe area top (상태바 높이)
    private var safeAreaTop: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.safeAreaInsets.top ?? 0
    }
    
    // 네비게이션 바 콘텐츠 하단 Y (safeTop + 44pt), global 좌표 기준
    private var navBarBottom: CGFloat {
        safeAreaTop + 44
    }
    
    // 타이틀 텍스트 및 네비게이션 바 하단의 거리
    // titleContentY(초기 global Y) - scrollContentOffset = 현재 프레임의 타이틀 global Y
    var titleNavOffset: CGFloat {
        (titleContentY - scrollContentOffset) - navBarBottom
    }
    
    // 투명 오버레이 투명도
    var overlayOpacity: Double {
        let fadeWindow: CGFloat = 30
        if titleNavOffset > fadeWindow { return 1 }
        if titleNavOffset <= 0 { return 0 }
        return Double(titleNavOffset / fadeWindow)
    }
    
    // hitTest 전환 기준: opacity 연속값 대신 명확한 임계값으로 스냅
    // 전환 구간(0 < opacity < 1)에서 두 네비게이션 바가 동시에 터치를 받는 문제 방지
    private var isOverlayActive: Bool { titleNavOffset > 15 }
    
    // 오버스크롤(음수 offset) 시 커버 이미지 확장 높이
    private var coverImageStretch: CGFloat {
        let pullDistance = max(0, -scrollContentOffset)
        guard pullDistance > 0 else { return 0 }
        return pullDistance + Constants.coverStretchCompensation
    }

    // 디자인 비율(402:500) 유지
    private var coverWidth: CGFloat {
        UIScreen.main.bounds.width
    }

    private var coverHeight: CGFloat {
        coverWidth * Constants.coverAspectRatio
    }
    
    // 오버레이 Y 위치 (ZStack-local 좌표)
    // actionButtonsY: global 좌표
    // 스크롤을 따라 올라가다가 nav bar 바로 아래(44pt)에서 클램프
    private var actionButtonsOverlayY: CGFloat {
        guard actionButtonsY != .greatestFiniteMagnitude else { return 0 }
        let localCurrentY = actionButtonsY - scrollContentOffset - safeAreaTop
        return max(localCurrentY, 44) // 44 = navBarBottom - safeAreaTop (ZStack-local 기준)
    }
    
    // 오버레이가 네비게이션 바에 고정된 상태인지 여부
    private var isActionButtonsSticky: Bool {
        guard actionButtonsY != .greatestFiniteMagnitude else { return false }
        return (actionButtonsY - scrollContentOffset) <= navBarBottom
    }
    
    // 앨범 삭제 실패 토스트 표시 후 자동 숨김
    func showDeleteAlbumToast() {
        withAnimation { isDeleteAlbumToastVisible = true }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { isDeleteAlbumToastVisible = false }
            logViewModel.consumeDeleteAlbumToast()
        }
    }
    
    // 저장공간 부족 토스트 표시 후 자동 숨김
    func showStorageFullToast() {
        withAnimation { isStorageFullToastVisible = true }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { isStorageFullToastVisible = false }
            logViewModel.consumeStorageFullFlag()
        }
    }
    
    // 로그 삭제 실패 토스트 표시 후 자동 숨김
    func showDeleteLogToast() {
        withAnimation { isDeleteLogToastVisible = true }
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            withAnimation { isDeleteLogToastVisible = false }
            logViewModel.consumeDeleteLogToast()
        }
    }
    
    // 신고 결과 토스트 표시 후 자동 숨김 (신고 시트가 닫힌 뒤 보이도록 잠시 후 표시)
    func showReportToast() {
        reportToastTask?.cancel()
        reportToastTask = Task {
            do {
                try await Task.sleep(for: .seconds(Constants.reportToastDelay))
                withAnimation { isReportToastVisible = true }
                try await Task.sleep(for: .seconds(Constants.reportToastDuration))
            } catch {
                return // 새 신고 결과를 표시하기 위해 취소됨
            }
            withAnimation { isReportToastVisible = false }
            logViewModel.consumeReportResult()
        }
    }
    
    // 앨범 메뉴 팝업 표시 헬퍼
    func showAlbumMenu() {
        withAnimation(.easeInOut(duration: Constants.menuAnimationDuration)) {
            isAlbumMenuVisible = true
        }
    }
    
    // 커버 이미지
    var coverImageSection: some View {
        VStack(spacing: 0) {
            coverImage
            
            // 앨범 정보
            VStack(alignment: .leading, spacing: Constants.infoTextSpacing) {
                /// 앨범 제목
                Text(albumTitle)
                    .font(.setPretendard(weight: .semiBold, size: Constants.titleFontSize))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .global).minY
                    } action: { minY in
                        // 스크롤 = 0 기준 초기 위치 1회만 측정
                        // 이후 위치 계산은 scrollContentOffset(KVO)으로 처리
                        guard titleContentY == .greatestFiniteMagnitude else { return }
                        titleContentY = minY
                    }
                
                /// 여행지
                Text(albumDestination)
                    .font(.setPretendard(weight: .medium, size: Constants.subtitleFontSize))
                    .foregroundStyle(Color("GrayScale/400"))
                    .lineLimit(1)
                
                /// 여행 날짜
                Text(albumDateText)
                    .font(.setPretendard(weight: .regular, size: Constants.dateFontSize))
                    .foregroundStyle(Color("GrayScale/400"))
                    .lineLimit(1)
            }
            // 블러 네비게이션 바 전환 시: 앨범 정보 텍스트 페이드아웃 + 살짝 위로 밀리는 효과
            .opacity(overlayOpacity)
            .offset(y: -(1 - overlayOpacity) * 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Constants.horizontalPadding)
            .padding(.top, Constants.infoTopPadding)
            .padding(.bottom, Constants.infoBottomPadding)
            .background(Color.white)
        }
    }
    
    // 커버 이미지: URL 없으면 placeholder 표시
    @ViewBuilder
    var coverImage: some View {
        AsyncImage(url: albumCoverImageUrl) { phase in
            switch phase {
            case .success(let image):
                image
                    .resizable()
                    .scaledToFill()
            default:
                Image("Placeholders/AlbumDetail")
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(
            width: coverWidth,
            height: coverHeight + coverImageStretch
        )
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: Constants.coverBottomCornerRadius,
                bottomTrailingRadius: Constants.coverBottomCornerRadius,
                topTrailingRadius: 0
            )
        )
        .offset(y: -coverImageStretch)
        .frame(width: coverWidth, height: coverHeight, alignment: .top)
        .appShadow(.mainCardImage)
    }
    
    var actionButtonsSection: some View {
        HStack(spacing: Constants.actionButtonSpacing) {
            /// 재생/일시정지
            AlbumDetailActionButton(
                title: musicService.isPlaying ? "일시정지" : "재생",
                systemImageName: musicService.isPlaying ? "Controls/Pause" : "Controls/Play",
                isAssetImage: true,
                referenceTitle: "일시정지",
                action: {
                    guard logViewModel.isMusicUrlReady else { return }
                    toggleMusic()
                }
            )
            .opacity(logViewModel.isMusicUrlReady ? 1.0 : 0.4)
            .disabled(!logViewModel.isMusicUrlReady)
            
            /// 로그 작성 버튼
            AlbumDetailActionButton(
                title: "로그 작성",
                systemImageName: "pencil.line",
                iconColor: Color("appPrimary/500"),
                action: { logPresentation = .create }
            )
        }
        .padding(.horizontal, Constants.horizontalPadding)
        .padding(.bottom, Constants.actionsBottomPadding)
        // 오버레이 활성화 시 원본 숨김 (레이아웃 공간은 유지)
        .opacity(isActionButtonsOverlayEnabled && actionButtonsY != .greatestFiniteMagnitude ? 0 : 1)
        .allowsHitTesting(!(isActionButtonsOverlayEnabled && actionButtonsY != .greatestFiniteMagnitude))
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
        } action: { minY in
            guard isActionButtonsOverlayEnabled else { return }
            guard actionButtonsY == .greatestFiniteMagnitude else { return }
            actionButtonsY = minY
        }
    }

    // 재생/일시정지 버튼 동작
    func toggleMusic() {
        currentPlayType = .manual
        musicService.toggle()
    }

    // 재생 상태 변화 -> 2초 청취 카운트 관리 (자동/수동 각각 진입당 1회 전송)
    func handlePlayingStateChange(isPlaying: Bool) {
        if isPlaying {
            musicPlayTask?.cancel()
            let playType = currentPlayType
            guard !loggedPlayTypes.contains(playType) else { return }
            musicPlayTask = Task { [thresholdSeconds = musicPlayThresholdSeconds] in
                try? await Task.sleep(nanoseconds: thresholdSeconds)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard !loggedPlayTypes.contains(playType), musicService.isPlaying else { return }
                    analytics.log(.musicPlay, parameters: [.playType: playType.rawValue])
                    loggedPlayTypes.insert(playType)
                }
            }
        } else {
            musicPlayTask?.cancel()
            musicPlayTask = nil
        }
    }

    // 상세 페이지 진짜 이탈 시 카운트 정리 (로그/수정 전환은 호출X)
    func resetMusicPlayTracking() {
        musicPlayTask?.cancel()
        musicPlayTask = nil
        currentPlayType = .auto
        loggedPlayTypes = []
    }

    // 스크롤을 따라 움직이다가 네비게이션 바에 도달하면 고정되는 액션 버튼 오버레이
    // VStack+spacer 방식: 뷰 이탈 애니메이션과 함께 자연스럽게 사라짐
    var actionButtonsOverlay: some View {
        Group {
            if actionButtonsY != .greatestFiniteMagnitude {
                VStack(spacing: 0) {
                    Color.clear.frame(height: actionButtonsOverlayY)
                    HStack(spacing: Constants.actionButtonSpacing) {
                        AlbumDetailActionButton(
                            title: musicService.isPlaying ? "일시정지" : "재생",
                            systemImageName: musicService.isPlaying ? "Controls/Pause" : "Controls/Play",
                            isAssetImage: true,
                            referenceTitle: "일시정지",
                            action: {
                                guard logViewModel.isMusicUrlReady else { return }
                                toggleMusic()
                            }
                        )
                        .opacity(logViewModel.isMusicUrlReady ? 1.0 : 0.4)
                        .disabled(!logViewModel.isMusicUrlReady)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 28))
                        
                        AlbumDetailActionButton(
                            title: "로그 작성",
                            systemImageName: "pencil.line",
                            iconColor: Color("appPrimary/500"),
                            action: { logPresentation = .create }
                        )
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 28))
                    }
                    .padding(.horizontal, Constants.horizontalPadding)
                    .padding(.bottom, Constants.actionsBottomPadding)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    
    // ViewModel 상태에 따라 빈 상태 / 로딩 / 로그 피드 표시
    @ViewBuilder
    func contentSection(proxy: ScrollViewProxy) -> some View {
        if !logViewModel.logs.isEmpty {
            AlbumDetailLogFeedSection(
                viewModel: logViewModel,
                onEdit: { logPresentation = .edit($0) },
                onRevealCard: { cardId, cardContentMaxY in
                    // 플로팅 버튼이 표시 중일 때만
                    guard showScrollToTop else { return }
                    // 접기 버튼이 플로팅 버튼 영역에 들어올 때만 스크롤
                    if let scrollView = observedScrollView {
                        let onScreenBottom = cardContentMaxY - scrollView.contentOffset.y
                        let safeBottom = scrollView.bounds.height - Constants.floatingButtonSafeInset
                        guard onScreenBottom > safeBottom else { return }
                    }
                    withAnimation(.easeInOut(duration: Constants.scrollToTopAnimationDuration)) {
                        proxy.scrollTo(cardId, anchor: .bottom)
                    }
                }
            )
        } else if logViewModel.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, Constants.emptyStateTopPadding)
        } else {
            AlbumDetailEmptyStateSection()
                .padding(.top, Constants.emptyStateTopPadding)
                .padding(.horizontal, Constants.horizontalPadding)
                .frame(maxWidth: .infinity)
                .frame(minHeight: Constants.emptyStateMinHeight, alignment: .top)
        }
    }
    
    // MARK: - 최상단 이동 버튼
    
    func scrollToTop(using proxy: ScrollViewProxy) {
        if let scrollView = observedScrollView {
            let topOffsetY = -scrollView.adjustedContentInset.top
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: topOffsetY), animated: true)
            return
        }
        
        withAnimation(.easeInOut(duration: 0.5)) {
            proxy.scrollTo("scrollTop", anchor: .top)
        }
    }

    func scrollToTopButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 0) {
                Image(systemName: "arrow.up")
                    .font(.system(size: Constants.scrollToTopIconSize, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(10)
            .frame(
                width: Constants.scrollToTopButtonSize,
                height: Constants.scrollToTopButtonSize,
                alignment: .center
            )
            .background(Color("appPrimary/500"))
            .cornerRadius(Constants.scrollToTopButtonSize / 2)
            // 최상단이동버튼 -> buttonTextField shadow
            .appShadow(.buttonTextField)
        }
        .padding(.trailing, Constants.scrollToTopTrailingPadding)
        .padding(.bottom, Constants.scrollToTopBottomPadding)
        .opacity(showScrollToTop ? 1 : 0)
        .animation(
            .easeInOut(duration: Constants.scrollToTopAnimationDuration),
            value: showScrollToTop
        )
        .allowsHitTesting(showScrollToTop)
    }
    
    // 앨범 옵션 팝업
    var albumMenuOverlay: some View {
        ZStack(alignment: .topTrailing) {
            // 팝업 외부 탭 감지: 투명 영역 전체 덮기
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: Constants.menuAnimationDuration)) {
                        isAlbumMenuVisible = false
                    }
                }
                .ignoresSafeArea()
            
            AlbumDetailAlbumMenuPopup(
                isMusicUrlReady: logViewModel.isMusicUrlReady,
                canReportMusic: logViewModel.canReportMusic,
                onDownloadMusic: {
                    isAlbumMenuVisible = false
                    Task { await logViewModel.downloadMusic(albumTitle: albumTitle) }
                },
                onEditAlbum: {
                    isAlbumMenuVisible = false
                    isEditPresented = true
                    onEditAlbumTap()
                },
                onDeleteAlbum: {
                    isAlbumMenuVisible = false
                    logViewModel.requestDeleteAlbum()
                },
                onReport: {
                    isAlbumMenuVisible = false
                    isReportSheetPresented = true
                }
            )
            .padding(.top, Constants.menuTopPadding)
            .padding(.trailing, Constants.menuTrailingPadding)
        }
    }
    
    func reloadAlbumHeader() async {
        guard let detail = await logViewModel.fetchAlbumDetail() else { return }
        
        albumTitle = detail.title?.isEmpty == false ? (detail.title ?? albumTitle) : albumTitle
        albumDestination = detail.region
        albumDateText = formatDateRange(
            startRaw: detail.travelStartDate,
            endRaw: detail.travelEndDate
        )
        albumCoverImageUrl = detail.coverImageUrl
        titleContentY = .greatestFiniteMagnitude
        actionButtonsY = .greatestFiniteMagnitude
    }
    
    func formatDateRange(startRaw: String, endRaw: String) -> String {
        let input = DateFormatter()
        input.locale = Locale(identifier: "en_US_POSIX")
        input.dateFormat = "yyyy-MM-dd"
        
        let output = DateFormatter()
        output.locale = Locale(identifier: "ko_KR")
        output.dateFormat = "yyyy년 M월 d일"
        
        guard let start = input.date(from: startRaw),
              let end = input.date(from: endRaw) else {
            return "\(startRaw) - \(endRaw)"
        }
        
        return "\(output.string(from: start)) - \(output.string(from: end))"
    }
}

// MARK: - ReportResult + Icon

private extension AlbumDetailViewModel.ReportResult {
    var iconName: String {
        switch self {
        case .succeeded: return "checkmark.circle"
        case .failed:    return "exclamationmark.circle"
        }
    }
}

// MARK: - Constants

private extension AlbumDetailView {
    
    enum Constants {
        // 신고 결과 토스트 (초)
        static let reportToastDelay: Double = 0.3
        static let reportToastDuration: Double = 3
        
        static let horizontalPadding: CGFloat = 20
        
        // 커버 이미지
        static let coverAspectRatio: CGFloat = 500.0 / 402.0
        static let coverBottomCornerRadius: CGFloat = 16
        static let coverStretchCompensation: CGFloat = 1
        static let placeholderIconSize: CGFloat = 44
        
        // 앨범 정보 텍스트
        static let infoTopPadding: CGFloat = 12
        static let infoBottomPadding: CGFloat = 16
        static let infoTextSpacing: CGFloat = 4
        static let titleFontSize: CGFloat = 20
        static let subtitleFontSize: CGFloat = 14
        static let dateFontSize: CGFloat = 12
        
        // 액션 버튼 영역
        static let actionButtonSpacing: CGFloat = 12
        static let actionsBottomPadding: CGFloat = 16
        
        // 빈 상태 영역
        static let emptyStateTopPadding: CGFloat = 56
        static let emptyStateMinHeight: CGFloat = 240
        
        // 앨범 옵션 팝업 위치
        static let menuTopPadding: CGFloat = 56
        static let menuTrailingPadding: CGFloat = 20
        static let menuAnimationDuration: CGFloat = 0.15
        
        // 블러 네비게이션 바 trailing 아이콘 크기
        static let navIconSize: CGFloat = 20
        static let navTouchTargetSize: CGFloat = 44
        
        // 최상단 이동 버튼
        // 버튼 표시 scrollOffset 기준 값
        static let scrollToTopThreshold: CGFloat = -300
        static let scrollToTopButtonSize: CGFloat = 48
        static let scrollToTopIconSize: CGFloat = 18
        static let scrollToTopTrailingPadding: CGFloat = 20
        static let scrollToTopBottomPadding: CGFloat = 40
        static let scrollToTopAnimationDuration: Double = 0.2
        // 플로팅 버튼이 차지하는 화면 하단 영역
        static let floatingButtonSafeInset: CGFloat = scrollToTopBottomPadding + scrollToTopButtonSize + 16
    }
}

// MARK: - LogPresentationState
// 로그 작성/수정 화면 전환 상태

private extension AlbumDetailView {
    
    enum LogPresentationState: Identifiable {
        case create
        case edit(AlbumLogEntry)
        
        var id: String {
            switch self {
            case .create:           return "create"
            case .edit(let entry):  return "edit-\(entry.id)"
            }
        }
    }
}

// MARK: - Preview

#Preview("로그 없음") {
    AlbumDetailView(
        displayModel: AlbumDetailDisplayModel(
            albumId: 1,
            title: "에펠탑 느낌나는 야경 도쿄타워",
            destination: "그레이트브리튼 북아일랜드 연합왕국 런던 마을",
            dateText: "2026년 11월 22일 - 2026년 11월 26일",
            coverImageUrl: nil,
            contentState: .empty,
            musicUrl: nil
        )
    )
}

#Preview("로그 있음") {
    AlbumDetailView(
        displayModel: AlbumDetailDisplayModel(
            albumId: 1,
            title: "에펠탑 느낌나는 야경 도쿄타워",
            destination: "그레이트브리튼 북아일랜드 연합왕국 런던 마을",
            dateText: "2026년 3월 20일 - 2026년 3월 24일",
            coverImageUrl: nil,
            contentState: .hasLogs,
            musicUrl: nil
        )
    )
}
