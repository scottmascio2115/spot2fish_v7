import XCTest
@testable import Spot2fish

final class UIImageDownscaleTests: XCTestCase {
    private func solidImage(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            .image { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
    }

    func testLandscapePhotoScalesLongestSideTo2048PreservingAspect() {
        let image = solidImage(width: 4032, height: 3024)

        let scaled = image.downscaled(to: 2048)

        XCTAssertEqual(scaled.size.width, 2048, accuracy: 1)
        XCTAssertEqual(scaled.size.height, 1536, accuracy: 1)
        XCTAssertEqual(scaled.scale, 1)
    }

    func testPortraitPhotoScalesByHeight() {
        let image = solidImage(width: 1500, height: 3000)

        let scaled = image.downscaled(to: 2048)

        XCTAssertEqual(scaled.size.height, 2048, accuracy: 1)
        XCTAssertEqual(scaled.size.width, 1024, accuracy: 1)
    }

    func testSmallImageIsReturnedUntouched() {
        let image = solidImage(width: 1000, height: 500)

        XCTAssertTrue(image.downscaled(to: 2048) === image)
    }

    func testExactLimitIsReturnedUntouched() {
        let image = solidImage(width: 2048, height: 2048)

        XCTAssertTrue(image.downscaled(to: 2048) === image)
    }
}
