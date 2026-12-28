//
//  InquiryService.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation
import Supabase

final class InquiryService: InquiryServiceProtocol {

    // MARK: - Constants

    private enum Constants {
        // 문의 저장 Edge Function
        static let function = "send-inquiry"
        // 하루 문의 횟수를 넘었을 때의 HTTP 상태 코드
        static let tooManyRequestsStatusCode = 429
    }

    // MARK: - Dependencies

    private let supabase: SupabaseClient
    private let deviceInfo: InquiryDeviceInfo

    // MARK: - Init

    init(
        supabase: SupabaseClient = SupabaseClientProvider.shared,
        deviceInfo: InquiryDeviceInfo = .current
    ) {
        self.supabase = supabase
        self.deviceInfo = deviceInfo
    }

    // MARK: - InquiryServiceProtocol

    // 문의 내용과 함께 확인에 필요한 앱·기기 정보 전송
    func sendInquiry(_ request: InquiryRequest) async throws {
        let payload = InquiryPayload(
            category: request.category.serverValue,
            replyEmail: request.replyEmail,
            content: request.content,
            appVersion: deviceInfo.appVersion,
            osVersion: deviceInfo.osVersion,
            deviceModel: deviceInfo.deviceModel
        )
        do {
            try await supabase.functions.invoke(
                Constants.function,
                options: FunctionInvokeOptions(body: payload)
            )
        } catch FunctionsError.httpError(Constants.tooManyRequestsStatusCode, _) {
            throw InquiryError.tooManyRequests
        }
    }
}

// MARK: - InquiryDeviceInfo

// 문의와 함께 보내는 앱·기기 정보
struct InquiryDeviceInfo {
    let appVersion: String
    let osVersion: String
    let deviceModel: String

    private static let unknownValue = "unknown"

    static var current: InquiryDeviceInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return InquiryDeviceInfo(
            appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? unknownValue,
            osVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            deviceModel: machineIdentifier
        )
    }

    // 기기 모델 식별자 (예: iPhone18,1)
    private static var machineIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let identifier = withUnsafeBytes(of: &systemInfo.machine) { buffer in
            String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self)
        }
        return identifier.isEmpty ? unknownValue : identifier
    }
}

// MARK: - InquiryCategory + Server Value

private extension InquiryCategory {
    // 문의 유형 -> DB 값 (inquiry_category)
    var serverValue: String {
        switch self {
        case .bug:        return "BUG"
        case .suggestion: return "SUGGESTION"
        case .etc:        return "ETC"
        }
    }
}

// MARK: - Request

// 문의 함수 요청 본문 (send-inquiry)
private nonisolated struct InquiryPayload: Encodable {
    let category: String
    let replyEmail: String
    let content: String
    let appVersion: String
    let osVersion: String
    let deviceModel: String
}
