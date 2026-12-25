//
//  AppUpdateWindowPresenter.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import SwiftUI
import UIKit

// 강제 업데이트 안내를 별도 창으로 표시
// - 앨범 상세처럼 전체 화면으로 열린 화면이나 시트 위에도 항상 표시
// - 아래 화면은 그대로 유지되어 안내가 해제되면 보던 화면으로 복귀
@MainActor
final class AppUpdateWindowPresenter {

    private var window: UIWindow?

    // 현재 화면에 이미 표시 중이면 유지하고, 화면이 다시 만들어졌으면 새 창으로 표시
    func show() {
        guard let scene = currentScene, window?.windowScene !== scene else { return }
        hide()

        // 입력 중이던 키보드가 안내를 가리지 않도록 내림
        scene.windows.forEach { $0.endEditing(true) }

        let hostingController = UIHostingController(rootView: AppUpdateView())
        hostingController.view.backgroundColor = .clear
        hostingController.view.accessibilityViewIsModal = true

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.rootViewController = hostingController
        // 다른 화면이 주 창 기준으로 안전 영역을 계산하므로 주 창으로 만들지 않고 표시만 함
        window.isHidden = false
        self.window = window
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }

    // 사용 중인 화면 우선, 없으면 연결된 화면
    private var currentScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}
