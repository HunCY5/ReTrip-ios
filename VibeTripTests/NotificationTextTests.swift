//
//  NotificationTextTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

// 알림 종류별 제목과 본문 검증 (한국어 환경)

import XCTest
@testable import VibeTrip

final class NotificationTextTests: XCTestCase {

    private enum Constants {
        static let albumId = "42"
    }

    func test_generating() async {
        let text = NotificationText(type: .generating(albumId: Constants.albumId), isRegeneration: false, albumTitle: nil)

        XCTAssertEqual(text.title, "앨범을 생성하는 중입니다.")
        XCTAssertEqual(text.body, "나만의 음악이 곧 탄생합니다. 완료되면 바로 알려드릴게요.")
    }

    // 완료: 앨범 제목이 있으면 포함, 없거나 비어 있으면 제목 없이 표시
    func test_completed_includesAlbumTitleWhenAvailable() async {
        let type = NotificationType.completed(albumId: Constants.albumId)

        XCTAssertEqual(
            NotificationText(type: type, isRegeneration: false, albumTitle: "제주의 여름").body,
            "세상에 하나뿐인 '제주의 여름'가 완성되었습니다.\n지금 바로 완성된 음악을 감상해 보세요."
        )
        for albumTitle in [nil, ""] {
            XCTAssertEqual(
                NotificationText(type: type, isRegeneration: false, albumTitle: albumTitle).body,
                "세상에 하나뿐인 앨범이 완성되었습니다.\n지금 바로 완성된 음악을 감상해 보세요."
            )
        }
    }

    // 실패: 처음 생성 실패와 재생성 실패를 구분
    func test_failed_distinguishesRegeneration() async {
        let type = NotificationType.failed(albumId: Constants.albumId)

        let first = NotificationText(type: type, isRegeneration: false, albumTitle: nil)
        XCTAssertEqual(first.title, "앨범 생성에 실패했습니다")
        XCTAssertEqual(first.body, "앨범 만들기를 다시 시도해 주세요.")

        let regeneration = NotificationText(type: type, isRegeneration: true, albumTitle: nil)
        XCTAssertEqual(regeneration.title, "음악 재생성에 실패했습니다")
        XCTAssertEqual(regeneration.body, "이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요.")
    }
}
