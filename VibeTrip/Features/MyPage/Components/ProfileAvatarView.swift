//
//  ProfileAvatarView.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import SwiftUI

// 원형 프로필 이미지
// - imageUrl이 없거나 불러오지 못하면 기본 그림 표시
struct ProfileAvatarView: View {

    let size: CGFloat
    var imageUrl: URL? = nil

    private enum Layout {
        static let backgroundColor = Color(red: 0.92, green: 0.92, blue: 0.98)
        // 얼굴이 원 가운데에 크게 보이도록 한 그림의 너비와 위쪽 여백 (원 지름 대비 비율)
        static let imageWidthRatio: CGFloat = 0.92
        static let imageTopRatio: CGFloat = 0.13
    }

    var body: some View {
        Group {
            if let imageUrl {
                AsyncImage(url: imageUrl) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    defaultImage
                }
            } else {
                defaultImage
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var defaultImage: some View {
        Layout.backgroundColor
            .overlay(alignment: .top) {
                Image("Placeholders/Profile")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * Layout.imageWidthRatio)
                    // 아래로 넘치는 부분은 원 모양에 맞춰 잘림
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, size * Layout.imageTopRatio)
            }
    }
}

// MARK: - Preview

#Preview {
    ProfileAvatarView(size: 120)
}
