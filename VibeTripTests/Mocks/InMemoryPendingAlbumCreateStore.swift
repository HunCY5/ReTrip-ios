//
//  InMemoryPendingAlbumCreateStore.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

// 앨범 생성 요청 기록 테스트용 저장소 (기기에 저장하지 않음)

import Foundation
@testable import VibeTrip

nonisolated final class InMemoryPendingAlbumCreateStore: PendingAlbumCreateStoreProtocol {

    private(set) var albumIds: Set<Int> = []

    func insert(_ albumId: Int) {
        albumIds.insert(albumId)
    }

    @discardableResult
    func remove(_ albumId: Int) -> Bool {
        albumIds.remove(albumId) != nil
    }

    func removeAll() {
        albumIds.removeAll()
    }
}
