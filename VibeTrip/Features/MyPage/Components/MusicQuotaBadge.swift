//
//  MusicQuotaBadge.swift
//  VibeTrip
//
//  Created by CHOI on 12/28/26.
//

import SwiftUI

// 오늘 남은 음악 생성 횟수 배지 (예: 오늘 남은 횟수 3/5)
// - 모두 사용하면 회색으로 표시, 무제한이면 미표시
struct MusicQuotaBadge: View {

    let quota: MusicQuota

    private enum Layout {
        static let fontSize: CGFloat = 14
        static let iconSize: CGFloat = 13
        static let iconSpacing: CGFloat = 5
        static let horizontalPadding: CGFloat = 12
        static let verticalPadding: CGFloat = 7
    }

    var body: some View {
        if let dailyLimit = quota.dailyLimit, let remainingCount = quota.remainingCount {
            HStack(spacing: Layout.iconSpacing) {
                Image(systemName: "music.note")
                    .font(.system(size: Layout.iconSize, weight: .semibold))
                    .accessibilityHidden(true)
                Text("오늘 남은 횟수 \(remainingCount)/\(dailyLimit)")
                    .font(Font.setPretendard(weight: .semiBold, size: Layout.fontSize))
            }
            .foregroundStyle(quota.isExhausted ? Color("GrayScale/600") : Color("appPrimary/500"))
            .padding(.horizontal, Layout.horizontalPadding)
            .padding(.vertical, Layout.verticalPadding)
            .background(quota.isExhausted ? Color("GrayScale/100") : Color("appPrimary/50"))
            .clipShape(Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("오늘 남은 음악 생성 횟수 \(dailyLimit)번 중 \(remainingCount)번")
        }
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: 16) {
        MusicQuotaBadge(quota: MusicQuota(dailyLimit: 5, usedCount: 2))
        MusicQuotaBadge(quota: MusicQuota(dailyLimit: 5, usedCount: 5))
    }
}
