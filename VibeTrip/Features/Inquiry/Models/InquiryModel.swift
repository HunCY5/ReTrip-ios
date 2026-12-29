//
//  InquiryModel.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation

// MARK: - InquiryCategory

// 문의 유형
enum InquiryCategory: CaseIterable, Identifiable {
    case bug
    case suggestion
    case etc

    var id: Self { self }

    // 문의 화면에 표시할 문구
    var title: String {
        switch self {
        case .bug:        return String(localized: "오류 신고")
        case .suggestion: return String(localized: "기능 제안")
        case .etc:        return String(localized: "기타")
        }
    }
}

// MARK: - InquiryRequest

// 회원이 작성한 문의
struct InquiryRequest {
    let category: InquiryCategory
    let replyEmail: String
    let content: String
}

// MARK: - InquiryError

enum InquiryError: Error {
    // 하루에 보낼 수 있는 문의 수를 넘음
    case tooManyRequests
}
