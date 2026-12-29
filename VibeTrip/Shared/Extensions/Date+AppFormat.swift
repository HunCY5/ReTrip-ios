//
//  Date+AppFormat.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import Foundation

// 화면에 표시하는 날짜 형식 (앱 언어에 맞춰 표시)
nonisolated enum AppDateStyle: CaseIterable {
    case date              // 2026년 1월 12일 / Jan 12, 2026
    case monthDay          // 1월 12일 / Jan 12
    case monthDayWeekday   // 1월 12일 월요일 / Monday, Jan 12
    case yearMonth         // 2026년 1월 / January 2026
    case time              // 오전 11:40 / 11:40 AM

    func format(for language: AppLanguage) -> String {
        switch (self, language) {
        case (.date, .korean):             return "yyyy년 M월 d일"
        case (.date, .english):            return "MMM d, yyyy"
        case (.monthDay, .korean):         return "M월 d일"
        case (.monthDay, .english):        return "MMM d"
        case (.monthDayWeekday, .korean):  return "M월 d일 EEEE"
        case (.monthDayWeekday, .english): return "EEEE, MMM d"
        case (.yearMonth, .korean):        return "yyyy년 M월"
        case (.yearMonth, .english):       return "MMMM yyyy"
        case (.time, .korean):             return "a h:mm"
        case (.time, .english):            return "h:mm a"
        }
    }
}

nonisolated extension Date {

    // 화면 표시용 날짜 문구
    func appFormatted(_ style: AppDateStyle, language: AppLanguage = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.dateFormat = style.format(for: language)
        return formatter.string(from: self)
    }
}

// 여행 기간 표시 문구
nonisolated enum TravelDateText {

    private static let serverDateFormat = "yyyy-MM-dd"

    // 서버 날짜("yyyy-MM-dd") 두 개를 화면 표시용 기간으로 변환 (해석하지 못하면 받은 값 그대로 표시)
    static func range(startRaw: String, endRaw: String, language: AppLanguage = .current) -> String {
        "\(text(from: startRaw, language: language)) - \(text(from: endRaw, language: language))"
    }

    private static func text(from raw: String, language: AppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = serverDateFormat
        return formatter.date(from: raw)?.appFormatted(.date, language: language) ?? raw
    }
}
