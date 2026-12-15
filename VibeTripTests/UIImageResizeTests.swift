//
//  UIImageResizeTests.swift
//  VibeTrip
//
//  Created by CHOI on 12/2/26.
//

import XCTest
import UIKit
@testable import VibeTrip

final class UIImageResizeTests: XCTestCase {

    private let maxPixelLength: CGFloat = 1000
    private let albumCoverMaxPixelLength: CGFloat = 2048
    private let jpegHeader: [UInt8] = [0xFF, 0xD8]

    // 지정한 픽셀 크기·배율의 단색 이미지
    private func makeImage(width: CGFloat, height: CGFloat, scale: CGFloat = 1) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        let size = CGSize(width: width / scale, height: height / scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.blue.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - resized(maxPixelLength:)

    // 가로가 긴 큰 이미지 -> 가로가 기준값, 비율 유지
    func test_resized_landscapeOverLimit_fitsLongSide() {
        let image = makeImage(width: 4000, height: 3000)

        let resized = image.resized(maxPixelLength: maxPixelLength)

        XCTAssertEqual(resized.pixelSize, CGSize(width: 1000, height: 750))
    }

    // 세로가 긴 큰 이미지 -> 세로가 기준값, 비율 유지
    func test_resized_portraitOverLimit_fitsLongSide() {
        let image = makeImage(width: 3000, height: 4000)

        let resized = image.resized(maxPixelLength: maxPixelLength)

        XCTAssertEqual(resized.pixelSize, CGSize(width: 750, height: 1000))
    }

    // 배율이 있는 이미지 -> 포인트가 아닌 픽셀 기준으로 축소
    func test_resized_scaledImage_usesPixelSize() {
        let image = makeImage(width: 3000, height: 1500, scale: 3)

        let resized = image.resized(maxPixelLength: maxPixelLength)

        XCTAssertEqual(resized.pixelSize, CGSize(width: 1000, height: 500))
    }

    // 기준 이하 이미지 -> 확대하지 않고 그대로
    func test_resized_underLimit_keepsOriginal() {
        let image = makeImage(width: 800, height: 600)

        let resized = image.resized(maxPixelLength: maxPixelLength)

        XCTAssertTrue(resized === image)
    }

    // MARK: - albumCoverUploadData()

    // 고해상도 커버 -> 긴 변 2048px 이하 JPEG
    func test_albumCoverUploadData_largeImage_returnsResizedJPEG() throws {
        let image = makeImage(width: 8064, height: 6048)

        let data = try XCTUnwrap(image.albumCoverUploadData())
        let decoded = try XCTUnwrap(UIImage(data: data))

        XCTAssertEqual(Array(data.prefix(jpegHeader.count)), jpegHeader)
        XCTAssertEqual(max(decoded.pixelSize.width, decoded.pixelSize.height), albumCoverMaxPixelLength)
    }

    // 작은 커버 -> 크기 그대로 JPEG
    func test_albumCoverUploadData_smallImage_keepsSize() throws {
        let image = makeImage(width: 1200, height: 900)

        let data = try XCTUnwrap(image.albumCoverUploadData())
        let decoded = try XCTUnwrap(UIImage(data: data))

        XCTAssertEqual(Array(data.prefix(jpegHeader.count)), jpegHeader)
        XCTAssertEqual(decoded.pixelSize, CGSize(width: 1200, height: 900))
    }
}
