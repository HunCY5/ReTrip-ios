//
//  MusicQuotaModel.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation

// 오늘 음악 생성 횟수 (처음 생성과 재생성 포함, 한국 시간 자정에 초기화)
nonisolated struct MusicQuota: Decodable, Equatable {

    // 하루 제한 횟수, 무제한이면 nil
    let dailyLimit: Int?
    // 오늘 사용한 횟수
    let usedCount: Int

    enum CodingKeys: String, CodingKey {
        case dailyLimit = "daily_limit"
        case usedCount = "used_count"
    }

    // 오늘 남은 횟수, 무제한이면 nil
    var remainingCount: Int? {
        dailyLimit.map { max(0, $0 - usedCount) }
    }

    // 오늘 횟수를 모두 사용했는지
    var isExhausted: Bool {
        remainingCount == 0
    }
}

// MARK: - 안내 문구

nonisolated extension MusicQuota {

    static let exhaustedTitle = String(localized: "오늘 횟수를 모두 사용했어요")
    static let resetGuide = String(localized: "자정이 지나면 다시 만들 수 있어요.")

    // 남은 횟수 안내, 무제한이면 nil
    var remainingGuide: String? {
        guard let remainingCount else { return nil }
        return remainingCount > 0
            ? String(localized: "오늘 \(remainingCount)번 더 만들 수 있어요.")
            : "\(Self.exhaustedTitle)."
    }

    // 횟수를 모두 사용했을 때의 팝업 내용
    var exhaustedMessage: String {
        guard let dailyLimit, dailyLimit > 0 else { return Self.resetGuide }
        return String(localized: "음악은 하루 \(dailyLimit)번까지 만들 수 있어요.\n\(Self.resetGuide)")
    }
}
