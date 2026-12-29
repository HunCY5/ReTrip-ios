//
//  PolicyLinkTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

// 약관·정책 문서가 언어별로 서로 다른 문서를 여는지 검증

import XCTest
@testable import VibeTrip

final class PolicyLinkTests: XCTestCase {

    func test_terms_dependsOnLanguage() async {
        XCTAssertEqual(PolicyLink.terms(for: .korean).lastPathComponent, "RETRIP-436bd8a38451801c894edcc8f1c8f3f0")
        XCTAssertEqual(PolicyLink.terms(for: .english).lastPathComponent, "RETRIP-Terms-of-Service-445bd8a384518112b0d9e5a47b80c1a6")
    }

    func test_privacy_dependsOnLanguage() async {
        XCTAssertEqual(PolicyLink.privacy(for: .korean).lastPathComponent, "RETRIP-436bd8a384518040b56cc135aa656321")
        XCTAssertEqual(PolicyLink.privacy(for: .english).lastPathComponent, "RETRIP-Privacy-Policy-445bd8a38451810f84eac77a3722dd76")
    }

    func test_openSource_dependsOnLanguage() async {
        XCTAssertEqual(PolicyLink.openSource(for: .korean).lastPathComponent, "RETRIP-436bd8a38451808e9373efcea02550f1")
        XCTAssertEqual(PolicyLink.openSource(for: .english).lastPathComponent, "RETRIP-Open-Source-Licenses-445bd8a3845181cca6c9cefd550e473a")
    }

    // 화면에서 여는 문서는 앱 언어를 따름 (테스트는 한국어 환경)
    func test_currentLinks_followAppLanguage() async {
        XCTAssertEqual(PolicyLink.terms, PolicyLink.terms(for: .korean))
        XCTAssertEqual(PolicyLink.privacy, PolicyLink.privacy(for: .korean))
        XCTAssertEqual(PolicyLink.openSource, PolicyLink.openSource(for: .korean))
    }
}
