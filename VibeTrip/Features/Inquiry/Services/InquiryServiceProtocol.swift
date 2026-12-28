//
//  InquiryServiceProtocol.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation

// 문의 서비스 프로토콜
protocol InquiryServiceProtocol {
    /// 문의 전송 (하루 문의 횟수를 넘으면 InquiryError.tooManyRequests)
    func sendInquiry(_ request: InquiryRequest) async throws
}

#if DEBUG
// Mock 서비스 (Preview용)
final class MockInquiryService: InquiryServiceProtocol {
    func sendInquiry(_ request: InquiryRequest) async throws {}
}
#endif
