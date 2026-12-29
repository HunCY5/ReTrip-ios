//
//  AppUpdateService.swift
//  VibeTrip
//
//  Created by CHOI on 12/23/26.
//

import Foundation
import Supabase

final class AppUpdateService: AppUpdateServiceProtocol {

    // MARK: - Constants

    private enum Constants {
        static let table = "app_version_policy"
        static let minimumVersionColumn = "minimum_version"
        static let bundleIdColumn = "bundle_id"
    }

    // MARK: - Dependencies

    private let supabase: SupabaseClient
    // 배포용·개발용 앱의 최소 지원 버전을 구분하는 번들 ID
    private let bundleIdentifier: String?

    // MARK: - Init

    init(
        supabase: SupabaseClient = SupabaseClientProvider.shared,
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) {
        self.supabase = supabase
        self.bundleIdentifier = bundleIdentifier
    }

    // MARK: - AppUpdateServiceProtocol

    // 로그인 여부와 관계없이 조회 가능
    func fetchMinimumVersion() async throws -> AppVersion {
        let rows: [AppVersionPolicyRow] = try await supabase
            .from(Constants.table)
            .select(Constants.minimumVersionColumn)
            .eq(Constants.bundleIdColumn, value: bundleIdentifier ?? "")
            .execute()
            .value

        guard let row = rows.first, let version = AppVersion(row.minimumVersion) else {
            throw AppUpdateError.invalidMinimumVersion
        }
        return version
    }
}

// MARK: - Response

nonisolated private struct AppVersionPolicyRow: Decodable {
    let minimumVersion: String

    enum CodingKeys: String, CodingKey {
        case minimumVersion = "minimum_version"
    }
}
