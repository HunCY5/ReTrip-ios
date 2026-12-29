//
//  AppUpdateView.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import SwiftUI

// 강제 업데이트 안내: 업데이트 전까지 닫을 수 없는 단일 버튼 팝업
struct AppUpdateView: View {

    private enum Copy {
        static let title = String(localized: "업데이트가 필요해요")
        static let message = String(localized: "계속 이용하려면 최신 버전으로\n업데이트해 주세요.")
        static let update = String(localized: "업데이트하기")
    }

    @Environment(\.openURL) private var openURL

    var body: some View {
        ExitPopupView(
            title: Copy.title,
            message: Copy.message,
            onCancel: {},
            onConfirm: { openURL(AppStoreLink.app) },
            confirmTitle: Copy.update,
            cancelTitle: nil
        )
    }
}

// MARK: - Preview

#Preview {
    AppUpdateView()
}
