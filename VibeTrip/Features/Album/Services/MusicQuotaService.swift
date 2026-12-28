//
//  MusicQuotaService.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation
import Supabase

// 음악 생성 횟수 서비스 프로토콜
protocol MusicQuotaServiceProtocol {
    /// 로그인한 회원의 오늘 음악 생성 횟수 조회
    func fetchQuota() async throws -> MusicQuota
}

// 화면 안내용 조회 (실제 제한은 음악 생성 요청 시 서버에서 적용)
final class MusicQuotaService: MusicQuotaServiceProtocol {

    private enum Constants {
        // 본인의 하루 제한과 사용 횟수 조회 DB 함수
        static let function = "get_my_music_quota"
    }

    private let supabase: SupabaseClient

    init(supabase: SupabaseClient = SupabaseClientProvider.shared) {
        self.supabase = supabase
    }

    func fetchQuota() async throws -> MusicQuota {
        try await supabase.rpc(Constants.function).execute().value
    }
}
