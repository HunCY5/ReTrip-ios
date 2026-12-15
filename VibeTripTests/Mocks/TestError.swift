//
//  TestError.swift
//  VibeTrip
//
//  Created by CHOI on 12/13/26.
//

// 테스트용 공용 오류
// - 서비스 실패 시나리오에서 오류 종류와 무관하게 실패만 주입할 때 사용

import Foundation

enum TestError: Error {
    case stubbed
}
