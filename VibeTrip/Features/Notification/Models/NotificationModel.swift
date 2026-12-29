//
//  NotificationModel.swift
//  VibeTrip
//
//  Created by CHOI on 3/25/26.
//

import Foundation

// MARK: - NotificationType

// 알림 case
enum NotificationType {
    // 앨범 생성 중
    case generating(albumId: String?)
    // 앨범 생성 완료
    case completed(albumId: String) /// albumId: 이동할 앨범 식별자
    // 앨범 생성 실패 (albumId: 실패한 앨범 식별자, 재생성 실패도 포함)
    case failed(albumId: String?)
}

// MARK: - FailedAlbumDestination

// 실패 알림을 눌렀을 때 이동할 화면
enum FailedAlbumDestination {
    // 앨범 만들기 (처음 생성 실패면 실패한 앨범 정보로 채움)
    case makeAlbum(retrySource: MakeAlbumRetrySource?)
    // 앨범 상세 (재생성 실패로 이전 음악이 남았거나, 실패 후 늦게 완료된 앨범)
    case albumDetail(albumId: Int)

    // 실패한 앨범 조회 결과로 이동 화면 결정 (조회 불가·앨범 정보 없음은 빈 앨범 만들기)
    static func resolve(albumId: Int?, detail: AlbumDetail?) -> FailedAlbumDestination {
        guard let albumId, let detail else {
            return .makeAlbum(retrySource: nil)
        }
        if detail.musicUrl != nil {
            return .albumDetail(albumId: albumId)
        }
        guard detail.isMusicGenerationFailed else {
            return .makeAlbum(retrySource: nil)
        }
        return .makeAlbum(retrySource: MakeAlbumRetrySource(albumId: albumId, detail: detail))
    }
}

// MARK: - CreatingAlbumDestination

// 생성 중 알림을 눌렀을 때 이동할 화면
enum CreatingAlbumDestination {
    // 앨범 상세 (완성됐거나, 재생성 실패로 이전 음악이 남은 앨범)
    case albumDetail(albumId: Int)
    // 처음 생성에 실패한 앨범 정보로 채운 앨범 만들기
    case makeAlbum(retrySource: MakeAlbumRetrySource)
    // 생성 대기 화면 (아직 생성 중이거나, 네트워크·서버 오류로 상태를 확인하지 못한 앨범)
    case creationLoading(albumId: Int)
    // 삭제된 앨범 안내 (앨범이 삭제되면 알림의 앨범 식별자도 비워짐)
    case deletedAlbum

    // 앨범을 조회한 결과로 이동 화면 결정
    static func resolve(
        albumId: Int?,
        fetchAlbum: (Int) async throws -> AlbumDetail
    ) async -> CreatingAlbumDestination {
        guard let albumId else { return .deletedAlbum }
        do {
            let detail = try await fetchAlbum(albumId)
            if detail.musicUrl != nil {
                return .albumDetail(albumId: albumId)
            }
            if detail.isMusicGenerationFailed {
                return .makeAlbum(retrySource: MakeAlbumRetrySource(albumId: albumId, detail: detail))
            }
            return .creationLoading(albumId: albumId)
        } catch AlbumError.albumNotFound {
            return .deletedAlbum
        } catch {
            return .creationLoading(albumId: albumId)
        }
    }
}

// MARK: - NotificationItem

// 개별 알림 데이터
struct NotificationItem: Identifiable {
    let id: String              // 알림 고유 식별자
    let type: NotificationType  // 알림 종류
    let title: String           // 알림 제목
    let body: String            // 알림 본문
    let createdAt: Date         // 알림 생성 시각
    var isRead: Bool            // 읽음 여부
}
