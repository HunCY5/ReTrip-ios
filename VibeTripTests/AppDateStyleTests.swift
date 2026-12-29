//
//  AppDateStyleTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

// 언어별 날짜 표시 형식 검증

import XCTest
@testable import VibeTrip

final class AppDateStyleTests: XCTestCase {

    // 2026년 1월 12일 월요일 오전 11시 40분 (기기 시간대)
    private func makeDate() throws -> Date {
        try XCTUnwrap(
            Calendar(identifier: .gregorian).date(
                from: DateComponents(year: 2026, month: 1, day: 12, hour: 11, minute: 40)
            )
        )
    }

    func test_appFormatted_korean() async throws {
        let date = try makeDate()

        XCTAssertEqual(date.appFormatted(.date, language: .korean), "2026년 1월 12일")
        XCTAssertEqual(date.appFormatted(.monthDay, language: .korean), "1월 12일")
        XCTAssertEqual(date.appFormatted(.monthDayWeekday, language: .korean), "1월 12일 월요일")
        XCTAssertEqual(date.appFormatted(.yearMonth, language: .korean), "2026년 1월")
        XCTAssertEqual(date.appFormatted(.time, language: .korean), "오전 11:40")
    }

    func test_appFormatted_english() async throws {
        let date = try makeDate()

        XCTAssertEqual(date.appFormatted(.date, language: .english), "Jan 12, 2026")
        XCTAssertEqual(date.appFormatted(.monthDay, language: .english), "Jan 12")
        XCTAssertEqual(date.appFormatted(.monthDayWeekday, language: .english), "Monday, Jan 12")
        XCTAssertEqual(date.appFormatted(.yearMonth, language: .english), "January 2026")
        XCTAssertEqual(date.appFormatted(.time, language: .english), "11:40 AM")
    }

    // 서버 날짜 두 개 -> 여행 기간
    func test_travelDateRange_formatsServerDates() async {
        XCTAssertEqual(
            TravelDateText.range(startRaw: "2026-01-12", endRaw: "2026-01-15", language: .korean),
            "2026년 1월 12일 - 2026년 1월 15일"
        )
        XCTAssertEqual(
            TravelDateText.range(startRaw: "2026-01-12", endRaw: "2026-01-15", language: .english),
            "Jan 12, 2026 - Jan 15, 2026"
        )
    }

    // 해석하지 못한 날짜는 받은 값 그대로 표시
    func test_travelDateRange_invalidDate_keepsRawValue() async {
        XCTAssertEqual(
            TravelDateText.range(startRaw: "unknown", endRaw: "2026-01-15", language: .english),
            "unknown - Jan 15, 2026"
        )
    }
}
