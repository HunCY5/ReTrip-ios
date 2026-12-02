//
//  UIImage+Resize.swift
//  VibeTrip
//
//  Created by CHOI on 12/2/26.
//

import UIKit

extension UIImage {

    /// 픽셀 기준 크기 (포인트 크기 × 배율)
    var pixelSize: CGSize {
        CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// 긴 변이 기준 픽셀 수를 넘으면 비율을 유지한 채 줄인 이미지 반환
    /// - 기준 이하면 원본 그대로 반환 (확대하지 않음)
    /// - 결과 이미지는 배율 1로 그려 픽셀 크기와 포인트 크기가 같고, 사진 방향이 반영된 정방향
    func resized(maxPixelLength: CGFloat) -> UIImage {
        let pixelSize = pixelSize
        let longSide = max(pixelSize.width, pixelSize.height)
        guard longSide > maxPixelLength, maxPixelLength > 0 else { return self }

        let ratio = maxPixelLength / longSide
        let targetSize = CGSize(
            width: max((pixelSize.width * ratio).rounded(), 1),
            height: max((pixelSize.height * ratio).rounded(), 1)
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
