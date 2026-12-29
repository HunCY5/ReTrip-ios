//
//  LoginProviderIcon.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import SwiftUI

// 로그인한 소셜 계정을 나타내는 원형 아이콘 (프로필 그림 모서리에 표시)
struct LoginProviderIcon: View {

    let provider: LoginProvider

    private enum Layout {
        static let size: CGFloat = 28
        static let logoSize: CGFloat = 14
        // 프로필 그림과 구분되는 흰색 테두리
        static let borderWidth: CGFloat = 3
        static let kakaoColor = Color(red: 254 / 255, green: 229 / 255, blue: 0)
    }

    var body: some View {
        logo
            .frame(width: Layout.logoSize, height: Layout.logoSize)
            .frame(width: Layout.size, height: Layout.size)
            .background(backgroundColor)
            .clipShape(Circle())
            .padding(Layout.borderWidth)
            .background(Color.white, in: Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
    }

    @ViewBuilder
    private var logo: some View {
        switch provider {
        case .kakao:
            Image("Logos/Kakao")
                .resizable()
                .scaledToFit()
        case .apple:
            Image(systemName: "apple.logo")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.white)
        }
    }

    private var backgroundColor: Color {
        switch provider {
        case .kakao: return Layout.kakaoColor
        case .apple: return .black
        }
    }

    private var accessibilityLabel: String {
        switch provider {
        case .kakao: return String(localized: "카카오로 로그인함")
        case .apple: return String(localized: "Apple로 로그인함")
        }
    }
}

// MARK: - Preview

#Preview {
    HStack(spacing: 24) {
        ProfileAvatarView(size: 120)
            .overlay(alignment: .bottomTrailing) { LoginProviderIcon(provider: .kakao) }
        ProfileAvatarView(size: 120)
            .overlay(alignment: .bottomTrailing) { LoginProviderIcon(provider: .apple) }
    }
}
