//
//  InquiryView.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import SwiftUI

// 문의 작성 화면: 유형, 답장받을 이메일, 내용을 받아 전송
struct InquiryView: View {

    @StateObject private var viewModel: InquiryViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var toastTask: Task<Void, Never>?

    // 전송 성공 시 호출
    private let onSent: () -> Void

    private enum Field {
        case email
        case content
    }

    private enum Constants {
        static let horizontalPadding: CGFloat = 20
        static let topPadding: CGFloat = 24
        static let bottomPadding: CGFloat = 40
        static let sectionSpacing: CGFloat = 28
        static let titleSpacing: CGFloat = 10
        static let bodyFontSize: CGFloat = 16
        static let captionFontSize: CGFloat = 13
        static let counterFontSize: CGFloat = 12
        static let fieldHeight: CGFloat = 52
        static let fieldHorizontalPadding: CGFloat = 16
        static let fieldCornerRadius: CGFloat = 8
        static let editorHeight: CGFloat = 240
        // TextEditor 기본 안쪽 여백(가로 약 5, 세로 약 8)을 뺀 값 -> 안내 문구와 입력 위치 일치
        static let editorHorizontalPadding: CGFloat = 11
        static let editorVerticalPadding: CGFloat = 8
        static let counterAreaHeight: CGFloat = 36
        static let sendTouchSize: CGFloat = 44
        static let toastBottomPadding: CGFloat = 20
        static let toastDuration: Double = 3
    }

    // MARK: - Init

    init(memberEmail: String?, onSent: @escaping () -> Void) {
        self.init(viewModel: InquiryViewModel(memberEmail: memberEmail), onSent: onSent)
    }

    init(viewModel: @autoclosure @escaping () -> InquiryViewModel, onSent: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onSent = onSent
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: Constants.sectionSpacing) {
                    categorySection
                    emailSection
                    contentSection
                }
                .padding(.horizontal, Constants.horizontalPadding)
                .padding(.top, Constants.topPadding)
                .padding(.bottom, Constants.bottomPadding)
                // 빈 영역 탭으로 키보드 내리기
                .contentShape(Rectangle())
                .onTapGesture { focusedField = nil }
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { navigationBar }
            // 전송 중에는 뒤로가기와 입력 차단
            .allowsHitTesting(!viewModel.isSending)

            if let message = viewModel.toastMessage {
                AppToastView(message: message)
                    .padding(.bottom, Constants.toastBottomPadding)
                    .transition(.opacity)
            }

            if viewModel.isExitAlertPresented {
                exitPopup
            }
        }
        .background(Color.white)
        .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
        .onChange(of: viewModel.content) { _, _ in viewModel.limitContentLength() }
        .onChange(of: viewModel.toastMessage) { _, message in
            guard message != nil else { return }
            hideToastLater()
        }
        .onChange(of: viewModel.isSent) { _, isSent in
            guard isSent else { return }
            onSent()
            dismiss()
        }
    }
}

// MARK: - Subviews

private extension InquiryView {

    var navigationBar: some View {
        AppNavigationBar(title: String(localized: "문의하기"), style: .solidWhite, onBackTap: handleBackTap) {
            Button {
                focusedField = nil
                Task { await viewModel.send() }
            } label: {
                if viewModel.isSending {
                    ProgressView()
                        .tint(Color("appPrimary/500"))
                        .frame(width: Constants.sendTouchSize, height: Constants.sendTouchSize)
                } else {
                    Text("보내기")
                        .font(.setPretendard(weight: .semiBold, size: Constants.bodyFontSize))
                        .foregroundStyle(Color("appPrimary/500"))
                        .fixedSize()
                        .frame(minWidth: Constants.sendTouchSize, minHeight: Constants.sendTouchSize)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    // 문의 유형
    var categorySection: some View {
        section(title: String(localized: "문의 유형")) {
            MakeAlbumSegmentedControl(
                options: InquiryCategory.allCases,
                title: { $0.title },
                selection: viewModel.category,
                onSelect: { viewModel.category = $0 },
                fontSize: Constants.bodyFontSize
            )
        }
    }

    // 답장받을 이메일
    var emailSection: some View {
        section(title: String(localized: "답장받을 이메일")) {
            TextField(
                "",
                text: $viewModel.replyEmail,
                prompt: Text("이메일을 입력해주세요.").foregroundStyle(Color("GrayScale/300"))
            )
            .font(.setPretendard(weight: .regular, size: Constants.bodyFontSize))
            .foregroundStyle(Color.text)
            .keyboardType(.emailAddress)
            .textContentType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .submitLabel(.done)
            .focused($focusedField, equals: .email)
            .padding(.horizontal, Constants.fieldHorizontalPadding)
            .frame(height: Constants.fieldHeight)
            .modifier(InquiryFieldStyle(cornerRadius: Constants.fieldCornerRadius))
        }
    }

    // 문의 내용 + 글자 수 + 함께 보내는 정보 안내
    var contentSection: some View {
        section(title: String(localized: "문의 내용")) {
            VStack(spacing: 0) {
                TextEditor(text: $viewModel.content)
                    .font(.setPretendard(weight: .regular, size: Constants.bodyFontSize))
                    .foregroundStyle(Color.text)
                    .scrollContentBackground(.hidden)
                    .focused($focusedField, equals: .content)
                    .overlay(alignment: .topLeading) {
                        if viewModel.content.isEmpty {
                            Text("내용을 작성해주세요.")
                                .font(.setPretendard(weight: .regular, size: Constants.bodyFontSize))
                                .foregroundStyle(Color("GrayScale/300"))
                                .padding(.horizontal, Constants.fieldHorizontalPadding - Constants.editorHorizontalPadding)
                                .padding(.vertical, Constants.editorVerticalPadding)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, Constants.editorHorizontalPadding)
                    .padding(.top, Constants.editorVerticalPadding)

                Text("\(viewModel.contentLength)/\(InquiryViewModel.maxContentLength)")
                    .font(.setPretendard(weight: .medium, size: Constants.counterFontSize))
                    .foregroundStyle(Color("GrayScale/300"))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, Constants.fieldHorizontalPadding)
                    .frame(height: Constants.counterAreaHeight)
            }
            .frame(height: Constants.editorHeight)
            .modifier(InquiryFieldStyle(cornerRadius: Constants.fieldCornerRadius))

            Text("원활한 답변을 위해 앱 버전과 기기 정보가 함께 전송돼요.")
                .font(.setPretendard(weight: .regular, size: Constants.captionFontSize))
                .foregroundStyle(Color("GrayScale/400"))
        }
    }

    // 종료 확인 팝업
    var exitPopup: some View {
        ExitPopupView(
            title: String(localized: "작성을 멈출까요?"),
            message: String(localized: "지금 나가면 작성 중인 문의가 사라져요."),
            onCancel: { viewModel.isExitAlertPresented = false },
            onConfirm: {
                viewModel.isExitAlertPresented = false
                dismiss()
            },
            confirmTitle: String(localized: "나가기"),
            cancelTitle: String(localized: "계속 작성하기")
        )
    }

    // 섹션 제목 + 내용 공통 배치
    func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Constants.titleSpacing) {
            Text(title)
                .font(.setPretendard(weight: .semiBold, size: Constants.bodyFontSize))
                .foregroundStyle(Color.text)
            content()
        }
    }
}

// MARK: - Helpers

private extension InquiryView {

    func handleBackTap() {
        focusedField = nil
        if viewModel.hasUnsavedChanges {
            viewModel.isExitAlertPresented = true
        } else {
            dismiss()
        }
    }

    // 새 안내가 뜨면 이전 숨김 예약을 취소하고 다시 예약
    func hideToastLater() {
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(Constants.toastDuration))
            guard !Task.isCancelled else { return }
            viewModel.consumeToast()
        }
    }
}

// MARK: - InquiryFieldStyle

// 입력란 공통 배경과 테두리
private struct InquiryFieldStyle: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(Color("GrayScale/50"))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color("GrayScale/100"), lineWidth: 1)
            )
            .appShadow(.buttonTextField)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    InquiryView(
        viewModel: InquiryViewModel(memberEmail: "traveler@example.com", service: MockInquiryService()),
        onSent: {}
    )
}
#endif
