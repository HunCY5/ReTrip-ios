//
//  PolicyLink.swift
//  VibeTrip
//
//  Created by CHOI on 12/14/26.
//

import Foundation

// 약관·정책 문서 링크 (로그인 화면, 마이페이지에서 공통 사용)
// - 앱 언어에 맞는 문서를 엶
enum PolicyLink {

    // 서비스 이용약관
    static var terms: URL { terms(for: .current) }

    // 개인정보 처리방침
    static var privacy: URL { privacy(for: .current) }

    // 오픈소스 라이선스
    static var openSource: URL { openSource(for: .current) }

    static func terms(for language: AppLanguage) -> URL {
        switch language {
        case .korean:  return page("RETRIP-436bd8a38451801c894edcc8f1c8f3f0")
        case .english: return page("RETRIP-Terms-of-Service-445bd8a384518112b0d9e5a47b80c1a6")
        }
    }

    static func privacy(for language: AppLanguage) -> URL {
        switch language {
        case .korean:  return page("RETRIP-436bd8a384518040b56cc135aa656321")
        case .english: return page("RETRIP-Privacy-Policy-445bd8a38451810f84eac77a3722dd76")
        }
    }

    static func openSource(for language: AppLanguage) -> URL {
        switch language {
        case .korean:  return page("RETRIP-436bd8a38451808e9373efcea02550f1")
        case .english: return page("RETRIP-Open-Source-Licenses-445bd8a3845181cca6c9cefd550e473a")
        }
    }

    // 게시된 문서 주소
    private static func page(_ path: String) -> URL {
        URL(string: "https://sepia-chili-4c9.notion.site/\(path)")!
    }
}
