//
//  AppUpdateServiceProtocol.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import Foundation

protocol AppUpdateServiceProtocol {
    // 이 앱의 최소 지원 버전 조회
    func fetchMinimumVersion() async throws -> AppVersion
}
