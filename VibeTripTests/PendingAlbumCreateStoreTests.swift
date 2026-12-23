//
//  PendingAlbumCreateStoreTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import XCTest
@testable import VibeTrip

@MainActor
final class PendingAlbumCreateStoreTests: XCTestCase {

    private static let suiteName = "PendingAlbumCreateStoreTests"
    private var userDefaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        userDefaults = UserDefaults(suiteName: Self.suiteName)
        userDefaults.removePersistentDomain(forName: Self.suiteName)
    }

    override func tearDown() async throws {
        userDefaults.removePersistentDomain(forName: Self.suiteName)
        userDefaults = nil
        try await super.tearDown()
    }

    // 저장소를 새로 만들어도(앱 재시작) 기록 유지
    func test_insert_persistsAcrossInstances() async {
        PendingAlbumCreateStore(userDefaults: userDefaults).insert(10)
        PendingAlbumCreateStore(userDefaults: userDefaults).insert(11)

        XCTAssertEqual(PendingAlbumCreateStore(userDefaults: userDefaults).albumIds, [10, 11])
    }

    // 기록에 있던 앨범만 true, 두 번째 삭제는 false
    func test_remove_returnsTrueOnlyOnce() async {
        let store = PendingAlbumCreateStore(userDefaults: userDefaults)
        store.insert(10)

        XCTAssertTrue(store.remove(10))
        XCTAssertFalse(store.remove(10))
        XCTAssertTrue(store.albumIds.isEmpty)
    }

    func test_removeAll_clearsRecords() async {
        let store = PendingAlbumCreateStore(userDefaults: userDefaults)
        store.insert(10)
        store.insert(11)

        store.removeAll()

        XCTAssertTrue(store.albumIds.isEmpty)
    }
}
