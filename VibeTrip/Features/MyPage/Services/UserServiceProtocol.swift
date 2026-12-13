//
//  UserServiceProtocol.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import Foundation

// 사용자 서비스 프로토콜
protocol UserServiceProtocol {
    func fetchProfile() async throws -> UserProfile
    /// 회원 탈퇴: Apple 로그인 회원은 재인증으로 받은 인증 코드 전달 (그 외 nil)
    func deleteAccount(appleAuthorizationCode: String?) async throws
}

#if DEBUG
// Mock 서비스 (Preview / 테스트용)
final class MockUserService: UserServiceProtocol {

    var stubbedError: Error? = nil

    func fetchProfile() async throws -> UserProfile {
        if let error = stubbedError { throw error }
        return UserProfile.mock
    }

    // 탈퇴 요청에 전달된 Apple 인증 코드 (호출 검증용)
    private(set) var deletedAccountAppleCodes: [String?] = []

    func deleteAccount(appleAuthorizationCode: String?) async throws {
        deletedAccountAppleCodes.append(appleAuthorizationCode)
        if let error = stubbedError { throw error }
    }
}
#endif
