//
//  UIImage+AlbumCover.swift
//  VibeTrip
//
//  Created by CHOI on 12/2/26.
//

import UIKit

// 앨범 커버 업로드용 이미지 변환
// 사용: MakeAlbumViewModel, EditAlbumViewModel
extension UIImage {

    private enum AlbumCoverUpload {
        // 고해상도 사진도 저장소 용량 한도(10MB) 안에 들도록 긴 변 기준 축소
        static let maxPixelLength: CGFloat = 2048
        static let compressionQuality: CGFloat = 0.8
    }

    /// 긴 변을 기준 크기 이하로 줄인 뒤 JPEG로 변환한 커버 업로드 데이터
    func albumCoverUploadData() -> Data? {
        resized(maxPixelLength: AlbumCoverUpload.maxPixelLength)
            .jpegData(compressionQuality: AlbumCoverUpload.compressionQuality)
    }
}
