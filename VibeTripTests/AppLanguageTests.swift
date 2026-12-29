//
//  AppLanguageTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import XCTest
@testable import VibeTrip

final class AppLanguageTests: XCTestCase {

    // 한국어 기기만 한국어, 그 외 언어와 알 수 없는 값은 영어
    func test_init_koreanOnlyForKoreanLocalization() async {
        XCTAssertEqual(AppLanguage(localizationCode: "ko"), .korean)
        XCTAssertEqual(AppLanguage(localizationCode: "ko-KR"), .korean)
        XCTAssertEqual(AppLanguage(localizationCode: "en"), .english)
        XCTAssertEqual(AppLanguage(localizationCode: "ja"), .english)
        XCTAssertEqual(AppLanguage(localizationCode: nil), .english)
    }

    // 앨범 제목은 언어별로 최대 글자 수가 다름
    func test_albumTitleMaxLength_dependsOnLanguage() async {
        XCTAssertEqual(AppLanguage.korean.albumTitleMaxLength, 15)
        XCTAssertEqual(AppLanguage.english.albumTitleMaxLength, 30)
    }

    // 테스트는 테스트 플랜 설정에 따라 한국어로 실행
    func test_current_isKoreanInTestPlan() async {
        XCTAssertEqual(AppLanguage.current, .korean)
    }
}
