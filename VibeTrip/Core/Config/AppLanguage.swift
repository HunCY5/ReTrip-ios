//
//  AppLanguage.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import Foundation

// 앱에 표시되는 언어 (화면 문구, 날짜, 서버 요청, 약관 문서에서 공통 사용)
// - 기기 언어가 한국어면 한국어, 그 외에는 모두 영어
nonisolated enum AppLanguage: String, CaseIterable {
    case korean = "ko"
    case english = "en"

    // 현재 앱에 적용된 언어
    static var current: AppLanguage {
        AppLanguage(localizationCode: Bundle.main.preferredLocalizations.first)
    }

    init(localizationCode: String?) {
        self = localizationCode?.hasPrefix(AppLanguage.korean.rawValue) == true ? .korean : .english
    }

    // 날짜·요일 표시에 사용하는 지역 설정
    var locale: Locale {
        switch self {
        case .korean:  return Locale(identifier: "ko_KR")
        case .english: return Locale(identifier: "en_US")
        }
    }

    // 앨범 제목 최대 글자 수 (서버가 만드는 제목과 같은 기준)
    var albumTitleMaxLength: Int {
        switch self {
        case .korean:  return 15
        case .english: return 30
        }
    }
}
