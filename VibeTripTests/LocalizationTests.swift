//
//  LocalizationTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

// 앱에 포함된 한국어·영어 문구가 빠짐없이 짝을 이루는지 검증

import XCTest
@testable import VibeTrip

final class LocalizationTests: XCTestCase {

    // 한국어와 영어 문구의 항목이 같아야 함
    func test_koreanAndEnglish_haveSameKeys() async throws {
        let korean = try Self.table(for: .korean)
        let english = try Self.table(for: .english)

        XCTAssertFalse(korean.isEmpty)
        XCTAssertEqual(Set(korean.keys), Set(english.keys))
    }

    // 영어 문구에 한국어가 남아 있지 않아야 함
    func test_english_hasNoKoreanText() async throws {
        for (key, value) in try Self.table(for: .english) {
            XCTAssertNil(value.range(of: "[가-힣]", options: .regularExpression), "번역되지 않은 문구: \(key)")
        }
    }

    // 숫자·제목이 들어가는 자리의 수가 두 언어에서 같아야 함
    func test_placeholders_matchBetweenLanguages() async throws {
        let english = try Self.table(for: .english)
        for (key, korean) in try Self.table(for: .korean) {
            XCTAssertEqual(
                Self.placeholders(in: korean),
                Self.placeholders(in: english[key] ?? ""),
                "값이 들어가는 자리가 다른 문구: \(key)"
            )
        }
    }

    // MARK: - Helpers

    private static func table(for language: AppLanguage) throws -> [String: String] {
        let url = try XCTUnwrap(
            Bundle.main.url(
                forResource: "Localizable",
                withExtension: "strings",
                subdirectory: nil,
                localization: language.rawValue
            )
        )
        return try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
    }

    // 순서 표기(1$)를 뺀 값 종류 목록
    private static func placeholders(in text: String) -> [String] {
        text.matches(of: /%(?:\d+\$)?(lld|@)/).map { String($0.output.1) }.sorted()
    }
}
