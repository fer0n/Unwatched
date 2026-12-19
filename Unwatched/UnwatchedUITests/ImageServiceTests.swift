//
//  ImageServiceTests.swift
//  UnwatchedUITests
//

import Foundation
import XCTest
import UIKit
import UnwatchedShared

class ImageServiceTests: XCTestCase {

    private func thumbnail(content: CGRect, frame: CGRect? = nil) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 480, height: 360)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            if let frame {
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 45, width: 480, height: 270))
                UIColor.black.setFill()
                context.fill(frame)
            }
            UIColor.orange.setFill()
            context.fill(content)
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
    }

    func testLetterboxedThumbnailIsNotAShort() throws {
        let data = try thumbnail(content: CGRect(x: 0, y: 45, width: 480, height: 270))
        XCTAssertEqual(ImageService.isYtShort(data), false)
    }

    func testThumbnailWithoutBarsIsAShort() throws {
        let data = try thumbnail(content: CGRect(x: 0, y: 0, width: 480, height: 360))
        XCTAssertEqual(ImageService.isYtShort(data), true)
    }

    func testPortraitContentInABlackFrameIsAShort() throws {
        let data = try thumbnail(
            content: CGRect(x: 160, y: 45, width: 160, height: 270),
            frame: CGRect(x: 140, y: 45, width: 200, height: 270)
        )
        XCTAssertEqual(ImageService.isYtShort(data), true)
    }

    func testThumbnails() throws {
        try requireNetworkTests()
        let testData: [(String, Bool)] = [
            // basically impossible to detect
            ("https://i4.ytimg.com/vi/skdL0ePqErk/hqdefault.jpg", true),

            // v has color only on the very edge
            ("https://i.ytimg.com/vi/UXndgq_jEnk/hqdefault.jpg", true),

            // v short with partially black content
            ("https://i1.ytimg.com/vi/Pt3dHmQPSCU/hqdefault.jpg", true),

            ("https://i4.ytimg.com/vi/wU_81A3-VzA/hqdefault.jpg", true),
            ("https://i2.ytimg.com/vi/QTIh1CYYKv0/hqdefault.jpg", true),
            ("https://i3.ytimg.com/vi/r1q3OY8StvU/hqdefault.jpg", true),
            ("https://i1.ytimg.com/vi/xM563h8tKuU/hqdefault.jpg", true),
            ("https://i1.ytimg.com/vi/4HF3njpOSsA/hqdefault.jpg", true),

            ("https://i1.ytimg.com/vi/h3BKjZMGoIw/hqdefault.jpg", false),
            ("https://i2.ytimg.com/vi/Ir1xi2zeuug/hqdefault.jpg", false),
            ("https://i4.ytimg.com/vi/WwjHonzRd4E/hqdefault.jpg", false),
            ("https://i3.ytimg.com/vi/FVwV5BxJ8M4/hqdefault.jpg", false),
            ("https://i4.ytimg.com/vi/Wx-SSG0RVbY/hqdefault.jpg", false),
            ("https://i3.ytimg.com/vi/bexRHVRVc3s/hqdefault.jpg", false)

        ]

        for (url, expected) in testData {
            let url = URL(string: url)!
            XCTAssertEqual(isShortThumbnail(url), expected, "Failed for \(url)")
        }
    }

    func isShortThumbnail(_ url: URL) -> Bool? {
        guard let data = try? Data(contentsOf: url) else {
            XCTFail("Failed to load image data for testing")
            fatalError("no data loaded")
        }

        return ImageService.isYtShort(data)
    }
}
