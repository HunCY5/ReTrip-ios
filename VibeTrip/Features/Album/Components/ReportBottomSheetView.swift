//
//  ReportBottomSheetView.swift
//  VibeTrip
//

import SwiftUI

// MARK: - ReportBottomSheetView

struct ReportBottomSheetView: View {

    @Binding var isPresented: Bool

    // 신고 이유 선택 후 "신고하기" 탭 시 호출
    let onConfirm: (ReportReason) -> Void

    @State private var selectedReason: ReportReason = .inappropriateLyrics

    private enum Layout {
        static let sheetHeight: CGFloat        = 364
        static let horizontalPadding: CGFloat  = 20
        static let topPadding: CGFloat         = 28
        static let titleBodySpacing: CGFloat   = 12
        static let bodyLineSpacing: CGFloat    = 4
        static let bodyMinimumScale: CGFloat   = 0.85
        static let bodyOptionsSpacing: CGFloat = 16
        static let optionRowHeight: CGFloat    = 44
        static let radioTextSpacing: CGFloat   = 10
        static let radioSize: CGFloat          = 20
        static let radioDotSize: CGFloat       = 10
        static let radioStrokeWidth: CGFloat   = 1.5
        static let closeIconSize: CGFloat      = 18
        static let closeTouchSize: CGFloat     = 44
        static let buttonHeight: CGFloat       = 52
        static let buttonCornerRadius: CGFloat = 12
        static let bottomPadding: CGFloat      = 16
        static let titleFontSize: CGFloat      = 22
        static let bodyFontSize: CGFloat       = 16
        static let optionFontSize: CGFloat     = 16
        static let buttonFontSize: CGFloat     = 18
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // 타이틀 + X 버튼
            HStack(alignment: .center) {
                Text("신고 사유를 선택해주세요")
                    .font(Font.setPretendard(weight: .semiBold, size: Layout.titleFontSize))
                    .foregroundStyle(Color.text)

                Spacer()

                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: Layout.closeIconSize, weight: .medium))
                        .foregroundStyle(Color.text)
                        // 아이콘 위치는 여백에 맞추고 터치 영역만 확장
                        .frame(width: Layout.closeIconSize, height: Layout.closeIconSize)
                        .padding((Layout.closeTouchSize - Layout.closeIconSize) / 2)
                        .contentShape(Rectangle())
                }
                .padding(-(Layout.closeTouchSize - Layout.closeIconSize) / 2)
            }
            .padding(.top, Layout.topPadding)

            Spacer().frame(height: Layout.titleBodySpacing)

            // 보조 타이틀
            Text("신고하신 내용은 리트립 팀에서 신속하고 꼼꼼하게 검토하여\n안전한 서비스 환경을 만드는 데 반영하겠습니다.")
                .font(Font.setPretendard(weight: .regular, size: Layout.bodyFontSize))
                .foregroundStyle(Color.text)
                .lineSpacing(Layout.bodyLineSpacing)
                // 폭이 좁은 기기에서도 두 줄 유지
                .lineLimit(2)
                .minimumScaleFactor(Layout.bodyMinimumScale)

            Spacer().frame(height: Layout.bodyOptionsSpacing)

            // 라디오 버튼 목록
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ReportReason.allCases, id: \.self) { reason in
                    radioButton(for: reason)
                }
            }

            Spacer()

            // 신고하기 버튼
            Button {
                onConfirm(selectedReason)
            } label: {
                Text("신고하기")
                    .font(Font.setPretendard(weight: .semiBold, size: Layout.buttonFontSize))
                    .foregroundStyle(Color(red: 0.98, green: 0.98, blue: 0.98))
                    .frame(maxWidth: .infinity)
                    .frame(height: Layout.buttonHeight)
            }
            .background(Color("appPrimary/500"))
            .cornerRadius(Layout.buttonCornerRadius)
            .padding(.bottom, Layout.bottomPadding)
        }
        .padding(.horizontal, Layout.horizontalPadding)
        .background(Color.white)
        .presentationDetents([.height(Layout.sheetHeight)])
        .presentationDragIndicator(.hidden)
    }

    // MARK: - 라디오 버튼 항목

    @ViewBuilder
    private func radioButton(for reason: ReportReason) -> some View {
        let isSelected = selectedReason == reason

        HStack(spacing: Layout.radioTextSpacing) {
            // 라디오 서클
            ZStack {
                Circle()
                    .stroke(
                        isSelected ? Color("appPrimary/500") : Color("GrayScale/300"),
                        lineWidth: Layout.radioStrokeWidth
                    )
                    .frame(width: Layout.radioSize, height: Layout.radioSize)
                if isSelected {
                    Circle()
                        .fill(Color("appPrimary/500"))
                        .frame(width: Layout.radioDotSize, height: Layout.radioDotSize)
                }
            }

            Text(reason.title)
                .font(Font.setPretendard(weight: .regular, size: Layout.optionFontSize))
                .foregroundStyle(Color.text)
        }
        .frame(maxWidth: .infinity, minHeight: Layout.optionRowHeight, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            selectedReason = reason
        }
    }
}

// MARK: - Preview

#Preview("기본") {
    ReportBottomSheetView(isPresented: .constant(true), onConfirm: { _ in })
}

#Preview("선택됨") {
    struct PreviewWrapper: View {
        @State var isPresented = true
        var body: some View {
            Text("")
                .sheet(isPresented: $isPresented) {
                    ReportBottomSheetView(isPresented: $isPresented, onConfirm: { _ in })
                }
        }
    }
    return PreviewWrapper()
}
