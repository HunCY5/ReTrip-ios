//
//  PendingAlbumCreateStore.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

// 이 기기에서 생성을 요청하고 아직 결과를 확인하지 못한 앨범 기록
// 앱을 종료했다가 다시 켜도 생성 완료·실패를 앨범당 1회 집계하기 위해 사용

import Foundation

nonisolated protocol PendingAlbumCreateStoreProtocol {
    // 결과를 기다리는 앨범 ID 목록
    var albumIds: Set<Int> { get }

    // 생성 요청한 앨범 추가
    func insert(_ albumId: Int)

    // 기록 삭제 (기록에 있던 앨범이면 true)
    @discardableResult
    func remove(_ albumId: Int) -> Bool

    // 전체 삭제 (로그아웃·탈퇴 시)
    func removeAll()
}

nonisolated final class PendingAlbumCreateStore: PendingAlbumCreateStoreProtocol {

    private enum Constants {
        static let storageKey = "pendingCreateAlbumIds"
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var albumIds: Set<Int> {
        Set(userDefaults.array(forKey: Constants.storageKey) as? [Int] ?? [])
    }

    func insert(_ albumId: Int) {
        save(albumIds.union([albumId]))
    }

    @discardableResult
    func remove(_ albumId: Int) -> Bool {
        var storedIds = albumIds
        guard storedIds.remove(albumId) != nil else { return false }
        save(storedIds)
        return true
    }

    func removeAll() {
        userDefaults.removeObject(forKey: Constants.storageKey)
    }

    private func save(_ albumIds: Set<Int>) {
        userDefaults.set(Array(albumIds), forKey: Constants.storageKey)
    }
}
