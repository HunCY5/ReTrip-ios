//
//  InquiryViewModel.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import Foundation
import Combine

@MainActor
final class InquiryViewModel: ObservableObject {

    // 입력 가능한 최대 글자 수
    static let maxContentLength = 1_000

    // MARK: - Published

    @Published var category: InquiryCategory?
    @Published var replyEmail: String
    @Published var content: String = ""
    @Published var isExitAlertPresented: Bool = false
    @Published private(set) var toastMessage: String?
    // 전송 요청 진행 중 여부
    @Published private(set) var isSending: Bool = false
    // 전송 성공 여부 (화면 닫기 트리거)
    @Published private(set) var isSent: Bool = false

    // MARK: - Private

    private let service: InquiryServiceProtocol

    private enum Constants {
        static let maxEmailLength = 254
        static let emailPattern = #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#
        // 애플 "나의 이메일 가리기" 주소
        static let appleRelayEmailSuffix = "@privaterelay.appleid.com"
    }

    private enum Message {
        static let categoryRequired = String(localized: "문의 유형을 선택해 주세요.")
        static let emailRequired = String(localized: "답장받을 이메일을 입력해 주세요.")
        static let emailInvalid = String(localized: "이메일 형식을 확인해 주세요.")
        static let contentRequired = String(localized: "문의 내용을 작성해 주세요.")
        static let sendFailed = String(localized: "문의를 보내지 못했어요.")
        static let tooManyRequests = String(localized: "오늘은 더 이상 문의를 보낼 수 없어요.")
    }

    // MARK: - Init

    // memberEmail: 답장받을 이메일에 미리 채울 회원 이메일
    // - 애플 가림 주소는 운영자가 보낸 답장이 도착하지 않을 수 있어 직접 입력받음
    init(memberEmail: String?, service: InquiryServiceProtocol = InquiryService()) {
        let email = memberEmail ?? ""
        self.replyEmail = email.lowercased().hasSuffix(Constants.appleRelayEmailSuffix) ? "" : email
        self.service = service
    }

    // MARK: - Computed

    // 서버와 같은 기준(문자 코드 수)으로 계산한 글자 수
    var contentLength: Int {
        content.unicodeScalars.count
    }

    // 작성한 내용이 있으면 나가기 전에 확인
    var hasUnsavedChanges: Bool {
        !trimmedContent.isEmpty
    }

    private var trimmedContent: String {
        content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmail: String {
        replyEmail.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Methods

    // 최대 글자 수를 넘으면 뒷부분 제거 (여러 문자 코드로 된 이모지는 중간에서 자르지 않음)
    func limitContentLength() {
        guard contentLength > Self.maxContentLength else { return }
        var length = 0
        let limited = content.prefix { character in
            length += character.unicodeScalars.count
            return length <= Self.maxContentLength
        }
        content = String(limited)
    }

    // 입력 확인 후 문의 전송 (실패하면 작성한 내용 유지)
    func send() async {
        guard !isSending, !isSent else { return }
        guard let category else {
            toastMessage = Message.categoryRequired
            return
        }
        if let message = inputErrorMessage {
            toastMessage = message
            return
        }

        isSending = true
        defer { isSending = false }
        do {
            try await service.sendInquiry(
                InquiryRequest(category: category, replyEmail: trimmedEmail, content: trimmedContent)
            )
            isSent = true
        } catch InquiryError.tooManyRequests {
            toastMessage = Message.tooManyRequests
        } catch {
            toastMessage = Message.sendFailed
        }
    }

    func consumeToast() {
        toastMessage = nil
    }

    // MARK: - Private Methods

    // 이메일·내용 입력 오류 안내 문구, 문제가 없으면 nil
    private var inputErrorMessage: String? {
        if trimmedEmail.isEmpty {
            return Message.emailRequired
        }
        guard trimmedEmail.unicodeScalars.count <= Constants.maxEmailLength,
              trimmedEmail.range(of: Constants.emailPattern, options: .regularExpression) != nil else {
            return Message.emailInvalid
        }
        return trimmedContent.isEmpty ? Message.contentRequired : nil
    }
}
