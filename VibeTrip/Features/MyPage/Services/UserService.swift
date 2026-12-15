//
//  UserService.swift
//  VibeTrip
//
//  Created by CHOI on 3/23/26.
//

import Foundation
import Supabase

final class UserService: UserServiceProtocol {

    // MARK: - Constants

    private enum Constants {
        // 본인 프로필 + 앨범·기록 수 조회 DB 함수
        static let profileFunction = "get_my_profile"
        // 이름 미제공 회원(애플 재로그인 등)의 닉네임 표시값
        static let emptyNicknamePlaceholder = "-"
        // 회원 탈퇴 Edge Function
        static let withdrawFunction = "withdraw-member"
    }

    // MARK: - Dependencies

    private let supabase: SupabaseClient
    // Apple 토큰 해지 시 인증 코드를 발급받은 앱 번들 ID
    private let bundleIdentifier: String?

    // MARK: - Init

    init(
        supabase: SupabaseClient = SupabaseClientProvider.shared,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) {
        self.supabase = supabase
        self.bundleIdentifier = bundleIdentifier
    }

    // MARK: - UserServiceProtocol

    // Supabase에서 로그인한 회원의 프로필과 앨범·기록 수 조회
    func fetchProfile() async throws -> UserProfile {
        let response: MyProfileResponse = try await supabase
            .rpc(Constants.profileFunction)
            .execute()
            .value

        let trimmedName = response.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return UserProfile(
            nickname: trimmedName.isEmpty ? Constants.emptyNicknamePlaceholder : trimmedName,
            email: response.email,
            profileImageUrl: response.profileImageUrl,
            albumCount: response.albumCount,
            albumLogCount: response.albumLogCount
        )
    }

    // 탈퇴 함수 호출: 저장 파일·회원 데이터·인증 계정 삭제
    // - Apple 로그인 회원은 재인증으로 받은 인증 코드와 번들 ID를 함께 보내 Apple 토큰 해지
    func deleteAccount(appleAuthorizationCode: String?) async throws {
        guard let appleAuthorizationCode else {
            try await supabase.functions.invoke(Constants.withdrawFunction)
            return
        }
        try await supabase.functions.invoke(
            Constants.withdrawFunction,
            options: FunctionInvokeOptions(
                body: WithdrawRequest(
                    authorizationCode: appleAuthorizationCode,
                    clientId: bundleIdentifier ?? ""
                )
            )
        )
    }
}

// MARK: - Request

// 탈퇴 함수 요청 본문 (Apple 로그인 회원)
private struct WithdrawRequest: Encodable {
    let authorizationCode: String
    let clientId: String
}

// MARK: - Response

// get_my_profile 응답
private struct MyProfileResponse: Decodable {
    let name: String
    let email: String?
    let profileImageUrl: String?
    let albumCount: Int
    let albumLogCount: Int

    enum CodingKeys: String, CodingKey {
        case name
        case email
        case profileImageUrl = "profile_image_url"
        case albumCount = "album_count"
        case albumLogCount = "album_log_count"
    }
}
