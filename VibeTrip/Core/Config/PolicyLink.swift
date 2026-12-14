//
//  PolicyLink.swift
//  VibeTrip
//
//  Created by CHOI on 12/14/26.
//

import Foundation

// 약관·정책 문서 링크 (로그인 화면, 마이페이지에서 공통 사용)
enum PolicyLink {

    // 서비스 이용약관
    static let terms = URL(string: "https://sepia-chili-4c9.notion.site/RETRIP-436bd8a38451801c894edcc8f1c8f3f0")!

    // 개인정보 처리방침
    static let privacy = URL(string: "https://sepia-chili-4c9.notion.site/RETRIP-436bd8a384518040b56cc135aa656321")!

    // 오픈소스 라이선스
    static let openSource = URL(string: "https://sepia-chili-4c9.notion.site/RETRIP-436bd8a38451808e9373efcea02550f1")!
}
