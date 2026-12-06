import CoreImage
import UIKit
import XCTest
@testable import MyApp

@MainActor final class ProfileAvatarCropTests: XCTestCase {
    private func source() -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200), format: format).image { renderer in
            UIColor.red.setFill(); renderer.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
            UIColor.blue.setFill(); renderer.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        }
    }
    private func pixel(_ image: UIImage, x: CGFloat, y: CGFloat) throws -> [UInt8] {
        let cg = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: 4)
        CIContext().render(CIImage(cgImage: cg), toBitmap: &bytes, rowBytes: 4,
                           bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBA8,
                           colorSpace: CGColorSpaceCreateDeviceRGB())
        return bytes
    }
    func testNativeCropViewportZoomAndPanSelectActualSourcePixels() throws {
        let surface = ProfileAvatarCropViewport.Surface(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        surface.setImage(source()); surface.layoutIfNeeded()
        XCTAssertEqual(surface.scroll.minimumZoomScale, 1, accuracy: 0.001)
        surface.scroll.contentOffset = CGPoint(x: 200, y: 0)
        let right = try XCTUnwrap(surface.croppedImage())
        XCTAssertEqual(right.size, CGSize(width: 200, height: 200))
        XCTAssertGreaterThan(try pixel(right, x: 100, y: 100)[2], 240)
        surface.scroll.setZoomScale(2, animated: false)
        surface.scroll.contentOffset = CGPoint(x: 400, y: 0)
        let zoomed = try XCTUnwrap(surface.croppedImage())
        XCTAssertEqual(zoomed.size, CGSize(width: 100, height: 100))
        XCTAssertGreaterThan(try pixel(zoomed, x: 50, y: 50)[2], 240)
        surface.resetCrop(); surface.layoutIfNeeded()
        XCTAssertEqual(surface.scroll.zoomScale, 1, accuracy: 0.001)
        let reset = try XCTUnwrap(surface.croppedImage())
        XCTAssertGreaterThan(try pixel(reset, x: 20, y: 100)[0], 240)
        XCTAssertGreaterThan(try pixel(reset, x: 180, y: 100)[2], 240)
    }
    func testOrientationAndRotationAreNormalizedBeforeClampedSquareCrop() throws {
        let raw = try XCTUnwrap(source().cgImage)
        let oriented = UIImage(cgImage: raw, scale: 1, orientation: .right)
        let normalized = ProfileAvatarImage.normalized(oriented)
        XCTAssertEqual(normalized.imageOrientation, .up)
        XCTAssertEqual(normalized.size, CGSize(width: 200, height: 400))
        let turned = ProfileAvatarImage.quarterTurn(normalized)
        XCTAssertEqual(turned.imageOrientation, .up)
        XCTAssertEqual(turned.size, CGSize(width: 400, height: 200))
        let crop = try XCTUnwrap(ProfileAvatarImage.crop(turned, visibleRect: CGRect(x: 999, y: -100, width: 150, height: 150)))
        XCTAssertEqual(crop.size, CGSize(width: 150, height: 150))
        XCTAssertEqual(crop.imageOrientation, .up)
        XCTAssertEqual(try pixel(crop, x: 75, y: 75)[3], 255, "Bounce clamping must not expose a transparent border.")
    }
}
