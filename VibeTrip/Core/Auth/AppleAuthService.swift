//
//  AppleAuthService.swift
//  VibeTrip
//
//  Created by CHOI on 3/20/26.
//

// 애플 로그인 서비스 구현체
// ASAuthorizationController를 직접 생성해 코드로 Apple 로그인 UI 트리거
// 로그인 성공 시: (identityToken, fullName) 반환
// 사용자 취소 시: LoginError.cancelled throw
// 탈퇴 재인증 시: Apple 토큰 해지용 authorizationCode 반환

import Foundation
import AuthenticationServices
import UIKit

final class AppleAuthService: NSObject, AppleAuthServiceProtocol {

    private var continuation: CheckedContinuation<(identityToken: String, fullName: String?), Error>?
    // 탈퇴 재인증 결과 대기 (로그인과 별도)
    private var authorizationCodeContinuation: CheckedContinuation<String, Error>?
    // ASAuthorizationController를 강한 참조로 유지 (auth 완료 전 해제 방지)
    private var controller: ASAuthorizationController?

    // delegate 콜백(성공/취소/실패) 대기 -> 네트워크 타임아웃은 백엔드 통신 구간에서 담당.
    func login(nonce: String) async throws -> (identityToken: String, fullName: String?) {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.requestedScopes = [.fullName, .email]
            request.nonce = nonce

            perform(request)
        }
    }

    // 탈퇴 전 재인증: 이름·이메일 없이 인증 코드만 요청
    func requestAuthorizationCode() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.authorizationCodeContinuation = continuation
            perform(ASAuthorizationAppleIDProvider().createRequest())
        }
    }

    private func perform(_ request: ASAuthorizationAppleIDRequest) {
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        self.controller = controller
        controller.performRequests()
    }
}

// MARK: - ASAuthorizationControllerDelegate

extension AppleAuthService: ASAuthorizationControllerDelegate {

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        defer { self.controller = nil }

        // 탈퇴 재인증: 인증 코드 반환
        if let authorizationCodeContinuation {
            self.authorizationCodeContinuation = nil
            guard
                let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                let codeData = credential.authorizationCode,
                let authorizationCode = String(data: codeData, encoding: .utf8)
            else {
                authorizationCodeContinuation.resume(throwing: LoginError.providerError)
                return
            }
            authorizationCodeContinuation.resume(returning: authorizationCode)
            return
        }

        guard
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let tokenData = credential.identityToken,
            let identityToken = String(data: tokenData, encoding: .utf8)
        else {
            continuation?.resume(throwing: LoginError.providerError)
            continuation = nil
            return
        }

        let nameParts = [credential.fullName?.givenName, credential.fullName?.familyName]
            .compactMap { $0 }
        let fullName: String? = nameParts.isEmpty ? nil : nameParts.joined(separator: " ")

        continuation?.resume(returning: (identityToken: identityToken, fullName: fullName))
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithError error: Error) {
        defer { self.controller = nil }

        let loginError: LoginError
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            loginError = .cancelled
        } else {
            loginError = .providerError
        }
        continuation?.resume(throwing: loginError)
        continuation = nil
        authorizationCodeContinuation?.resume(throwing: loginError)
        authorizationCodeContinuation = nil
    }
}

// MARK: - ASAuthorizationControllerPresentationContextProviding

extension AppleAuthService: ASAuthorizationControllerPresentationContextProviding {

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else {
            return UIWindow()
        }
        return scene.windows.first ?? UIWindow(windowScene: scene)
    }
}
