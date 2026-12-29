//
//  AppUpdateViewModel.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import Foundation
import Combine

@MainActor
final class AppUpdateViewModel: ObservableObject {

    // MARK: - Published

    // true: 현재 버전이 최소 지원 버전보다 낮아 업데이트 필요
    @Published private(set) var isUpdateRequired = false

    // MARK: - Private

    private let service: AppUpdateServiceProtocol
    private let currentVersion: AppVersion?
    // 앱 실행과 포그라운드 진입이 겹칠 때 중복 조회 방지
    private var isChecking = false

    // MARK: - Init

    init(
        service: AppUpdateServiceProtocol = AppUpdateService(),
        currentVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    ) {
        self.service = service
        self.currentVersion = currentVersion.flatMap { AppVersion($0) }
    }

    // MARK: - Methods

    // 최소 지원 버전 확인
    // - 확인에 실패하면 기존 상태 유지 (처음 확인 실패 시 앱 사용을 막지 않음)
    func checkMinimumVersion() async {
        guard !isChecking, let currentVersion else { return }
        isChecking = true
        defer { isChecking = false }

        do {
            let minimumVersion = try await service.fetchMinimumVersion()
            isUpdateRequired = currentVersion < minimumVersion
        } catch {
            #if DEBUG
            print("최소 지원 버전 확인 실패: \(error)")
            #endif
        }
    }
}
