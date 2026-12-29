//
//  StubMusicQuotaService.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation
@testable import VibeTrip

// 지정한 음악 생성 횟수를 반환 (nil이면 조회 실패)
final class StubMusicQuotaService: MusicQuotaServiceProtocol {

    var quota: MusicQuota?

    init(quota: MusicQuota?) {
        self.quota = quota
    }

    func fetchQuota() async throws -> MusicQuota {
        guard let quota else { throw TestError.stubbed }
        return quota
    }
}
