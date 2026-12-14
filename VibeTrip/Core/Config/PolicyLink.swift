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
    static let terms = URL(string: "https://www.notion.so/RETRIP-3366aa129c8e8046a8f0e90d7b1d78cb?source=copy_link")!

    // 개인정보 처리방침
    static let privacy = URL(string: "https://www.notion.so/RETRIP-3366aa129c8e8014bf10c55c890f67ad?source=copy_link")!

    // 오픈소스 라이선스
    static let openSource = URL(string: "https://www.notion.so/RETRIP-3376aa129c8e8088bf16dccfaa73ef4d?source=copy_link")!
}
