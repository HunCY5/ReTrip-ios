//
//  SupabaseAuthServiceTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/12/26.
//

import XCTest
import Supabase
@testable import VibeTrip

final class SupabaseAuthServiceTests: XCTestCase {

    private enum Fixture {
        static let providerMetadataKey = "provider"
        static let audience = "authenticated"
        static let appleProvider = "apple"
        static let kakaoProvider = "kakao"
        static let unknownProvider = "google"
        static let userDefaultsSuiteName = "SupabaseAuthServiceTests"
    }

    // MARK: - loginProvider(of:)

    // 애플로 가입한 회원은 애플
    func test_loginProvider_애플가입회원_애플반환() {
        let user = makeUser(signUpProvider: Fixture.appleProvider, identityProviders: [Fixture.appleProvider])

        XCTAssertEqual(SupabaseAuthService.loginProvider(of: user), .apple)
    }

    // 카카오로 가입한 회원은 카카오
    func test_loginProvider_카카오가입회원_카카오반환() {
        let user = makeUser(signUpProvider: Fixture.kakaoProvider, identityProviders: [Fixture.kakaoProvider])

        XCTAssertEqual(SupabaseAuthService.loginProvider(of: user), .kakao)
    }

    // 카카오로 가입 후 애플 계정이 연결된 회원은 애플 (탈퇴 시 Apple 토큰 해지 필요)
    func test_loginProvider_카카오가입후애플연결_애플반환() {
        let user = makeUser(
            signUpProvider: Fixture.kakaoProvider,
            identityProviders: [Fixture.kakaoProvider, Fixture.appleProvider]
        )

        XCTAssertEqual(SupabaseAuthService.loginProvider(of: user), .apple)
    }

    // 연결 계정 정보가 없으면 가입 시 제공자 사용
    func test_loginProvider_연결계정정보없음_가입제공자반환() {
        let user = makeUser(signUpProvider: Fixture.kakaoProvider, identityProviders: nil)

        XCTAssertEqual(SupabaseAuthService.loginProvider(of: user), .kakao)
    }

    // 지원하지 않는 제공자는 nil
    func test_loginProvider_지원하지않는제공자_nil반환() {
        let user = makeUser(signUpProvider: Fixture.unknownProvider, identityProviders: [Fixture.unknownProvider])

        XCTAssertNil(SupabaseAuthService.loginProvider(of: user))
    }

    // MARK: - signedInProvider(of:recordedProvider:)

    // 기기에 기록이 있으면 연결된 계정과 관계없이 기록 사용
    func test_signedInProvider_기록있음_기록반환() {
        let user = makeUser(
            signUpProvider: Fixture.kakaoProvider,
            identityProviders: [Fixture.kakaoProvider, Fixture.appleProvider]
        )

        XCTAssertEqual(SupabaseAuthService.signedInProvider(of: user, recordedProvider: .kakao), .kakao)
        XCTAssertEqual(SupabaseAuthService.signedInProvider(of: user, recordedProvider: .apple), .apple)
    }

    // 기록이 없으면 연결된 계정이 하나일 때만 표시
    func test_signedInProvider_기록없음_계정하나일때만반환() {
        let cases: [(signUp: String, linked: [String]?, expected: LoginProvider?)] = [
            (Fixture.kakaoProvider, [Fixture.kakaoProvider], .kakao),
            (Fixture.appleProvider, [Fixture.appleProvider], .apple),
            (Fixture.kakaoProvider, nil, .kakao),
            (Fixture.kakaoProvider, [Fixture.kakaoProvider, Fixture.appleProvider], nil),
            (Fixture.unknownProvider, [Fixture.unknownProvider], nil)
        ]
        for testCase in cases {
            let user = makeUser(signUpProvider: testCase.signUp, identityProviders: testCase.linked)
            XCTAssertEqual(
                SupabaseAuthService.signedInProvider(of: user, recordedProvider: nil),
                testCase.expected,
                "\(testCase)"
            )
        }
    }

    // MARK: - LoginProviderStore

    // 같은 회원의 기록만 반환하고, 새로 로그인하면 교체, 제거하면 없음
    func test_loginProviderStore_회원별기록() throws {
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: Fixture.userDefaultsSuiteName))
        userDefaults.removePersistentDomain(forName: Fixture.userDefaultsSuiteName)
        defer { userDefaults.removePersistentDomain(forName: Fixture.userDefaultsSuiteName) }
        let store = LoginProviderStore(userDefaults: userDefaults)
        let memberId = UUID()
        XCTAssertNil(store.provider(memberId: memberId))

        store.save(.kakao, memberId: memberId)
        XCTAssertEqual(store.provider(memberId: memberId), .kakao)
        XCTAssertNil(store.provider(memberId: UUID()))

        store.save(.apple, memberId: memberId)
        XCTAssertEqual(store.provider(memberId: memberId), .apple)

        store.remove()
        XCTAssertNil(store.provider(memberId: memberId))
    }

    // MARK: - Helpers

    private func makeUser(signUpProvider: String, identityProviders: [String]?) -> User {
        let userId = UUID()
        let identities = identityProviders?.map { provider in
            UserIdentity(
                id: UUID().uuidString,
                identityId: UUID(),
                userId: userId,
                identityData: [:],
                provider: provider,
                createdAt: nil,
                lastSignInAt: nil,
                updatedAt: nil
            )
        }
        return User(
            id: userId,
            appMetadata: [Fixture.providerMetadataKey: .string(signUpProvider)],
            userMetadata: [:],
            aud: Fixture.audience,
            createdAt: Date(),
            updatedAt: Date(),
            identities: identities
        )
    }
}
