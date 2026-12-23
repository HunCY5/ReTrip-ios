//
//  AppUpdateModel.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import Foundation

// MARK: - AppVersion

// 숫자와 점으로 된 앱 버전 (예: 1.0.10)
// - 자리별 숫자로 비교 (1.9 < 1.10)
// - 생략된 자리는 0으로 취급 (1.2 = 1.2.0)
nonisolated struct AppVersion: Comparable {

    private let components: [Int]

    // 숫자와 점 이외의 문자가 있거나 빈 자리가 있으면 nil
    init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil
        }
        guard numbers.count == parts.count else { return nil }

        // 끝자리 0을 제거해 1.2와 1.2.0을 같은 버전으로 취급
        var trimmed = numbers
        while trimmed.last == 0 {
            trimmed.removeLast()
        }
        components = trimmed
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

// MARK: - AppUpdateError

enum AppUpdateError: Error {
    // 최소 지원 버전 값이 없거나 형식이 잘못됨
    case invalidMinimumVersion
}
