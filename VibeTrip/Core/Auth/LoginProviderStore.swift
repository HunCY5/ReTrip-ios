//
//  LoginProviderStore.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import Foundation

// 이 기기에서 마지막으로 로그인한 소셜 제공자 기록
// - 카카오와 애플 계정이 연결된 회원은 서버 정보만으로 이번에 로그인한 방식을 알 수 없어 기기에 기록
// - 다른 회원으로 로그인하면 이전 기록은 사용하지 않음
struct LoginProviderStore {

    private enum Key {
        static let record = "lastLoginProvider"
        static let memberId = "memberId"
        static let provider = "provider"
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func save(_ provider: LoginProvider, memberId: UUID) {
        userDefaults.set(
            [Key.memberId: memberId.uuidString, Key.provider: provider.rawValue],
            forKey: Key.record
        )
    }

    // 해당 회원의 기록이 없으면 nil
    func provider(memberId: UUID) -> LoginProvider? {
        guard let record = userDefaults.dictionary(forKey: Key.record) as? [String: String],
              record[Key.memberId] == memberId.uuidString else { return nil }
        return record[Key.provider].flatMap(LoginProvider.init(rawValue:))
    }

    func remove() {
        userDefaults.removeObject(forKey: Key.record)
    }
}
