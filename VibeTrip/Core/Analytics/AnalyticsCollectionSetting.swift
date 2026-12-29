//
//  AnalyticsCollectionSetting.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

// 사용 통계 수집 여부 설정 (마이페이지에서 변경, 앱 실행 시 적용)

import Foundation

nonisolated struct AnalyticsCollectionSetting {

    private enum Constants {
        static let storageKey = "isAnalyticsCollectionEnabled"
        static let defaultValue = true
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var isEnabled: Bool {
        userDefaults.object(forKey: Constants.storageKey) as? Bool ?? Constants.defaultValue
    }

    func save(_ isEnabled: Bool) {
        userDefaults.set(isEnabled, forKey: Constants.storageKey)
    }
}
