//
//  NotificationText.swift
//  VibeTrip
//
//  Created by CHOI on 12/29/26.
//

import Foundation

// 알림 목록에 표시하는 제목과 본문 (알림 종류에 맞춰 앱 언어로 표시)
// - 서버가 저장한 문구는 한국어로 고정되어 있어 사용하지 않음
// - 푸시 문구(supabase/functions/_shared/alarm.ts)와 같은 내용이므로 바꿀 때 함께 수정
struct NotificationText {
    let title: String
    let body: String

    // isRegeneration: 음악 재생성 실패 여부
    // albumTitle: 완료 알림에 넣을 앨범 제목 (없으면 제목 없이 표시)
    init(type: NotificationType, isRegeneration: Bool, albumTitle: String?) {
        switch type {
        case .generating:
            title = String(localized: "앨범을 생성하는 중입니다.")
            body = String(localized: "나만의 음악이 곧 탄생합니다. 완료되면 바로 알려드릴게요.")
        case .completed:
            title = String(localized: "앨범 생성 완료!")
            if let albumTitle, !albumTitle.isEmpty {
                body = String(localized: "세상에 하나뿐인 '\(albumTitle)'가 완성되었습니다.\n지금 바로 완성된 음악을 감상해 보세요.")
            } else {
                body = String(localized: "세상에 하나뿐인 앨범이 완성되었습니다.\n지금 바로 완성된 음악을 감상해 보세요.")
            }
        case .failed where isRegeneration:
            title = String(localized: "음악 재생성에 실패했습니다")
            body = String(localized: "이전 음악은 그대로 들을 수 있어요. 앨범 수정에서 다시 시도해 주세요.")
        case .failed:
            title = String(localized: "앨범 생성에 실패했습니다")
            body = String(localized: "앨범 만들기를 다시 시도해 주세요.")
        }
    }
}
