import CoreGraphics
import Foundation
import ImageIO
import PlatformServices
import XCTest

#if PROOF_FULL_PLATFORM
import PlatformMac
#endif

final class NativeProofTests: XCTestCase {
    private func image(in space: CFString) throws -> CGImage {
        let colorSpace = try XCTUnwrap(CGColorSpace(name: space))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 24, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let color = try XCTUnwrap(CGColor(colorSpace: colorSpace, components: [0.42, 0.60, 0.28, 1]))
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: 24, height: 16))
        return try XCTUnwrap(context.makeImage())
    }

    private func nativeJPEG(_ image: CGImage, properties: [String: Any]) throws -> Data {
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes as CFMutableData, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return bytes as Data
    }

    private func readJPEG(_ data: Data) throws -> CGImageSource {
        XCTAssertEqual(Array(data.prefix(2)), [0xff, 0xd8])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source).map { $0 as String }, "public.jpeg")
        XCTAssertEqual(CGImageSourceGetCount(source), 1)
        return source
    }

    func testNativePhotoGPSPropertiesReachPortableModel() throws {
        let gps: [String: Any] = [
            kCGImagePropertyGPSLatitude as String: 33.4,
            kCGImagePropertyGPSLatitudeRef as String: "S",
            kCGImagePropertyGPSLongitude as String: 70.7,
            kCGImagePropertyGPSLongitudeRef as String: "W",
        ]
        let fixture = try nativeJPEG(image(in: CGColorSpace.sRGB), properties: [kCGImagePropertyGPSDictionary as String: gps])
        let source = try readJPEG(fixture)
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        let location = try XCTUnwrap(StoryCreationSourceLocation(photoProperties: properties))
        XCTAssertEqual(location.latitude, -33.4, accuracy: 0.0001)
        XCTAssertEqual(location.longitude, -70.7, accuracy: 0.0001)
        XCTAssertNil(StoryCreationSourceLocation(photoProperties: [:]))
    }

    func testPreviewJPEGAt60UsesNativeFallbackInSRGBAndP3() throws {
        #if PROOF_FULL_PLATFORM
        let previousProvider = Platform.current
        MacPlatform.install()
        defer { Platform.install(previousProvider) }
        let preview: (CGImage) -> Data? = { editedVideoFrameData($0) }
        #else
        let provider = MacPlatform()
        let preview: (CGImage) -> Data? = { editedVideoFrameData($0, encode: provider.jpegData) }
        #endif

        let previousEncoder = MacPlatform.compressJPEG
        defer { MacPlatform.compressJPEG = previousEncoder }
        var qualities: [Int32] = []
        for colorSpace in [CGColorSpace.sRGB, CGColorSpace.displayP3] {
            let frame = try image(in: colorSpace)
            MacPlatform.compressJPEG = { source, quality in
                XCTAssertTrue(source === frame)
                qualities.append(quality)
                return nil
            }
            let actualData = try XCTUnwrap(preview(frame))
            let actualSource = try readJPEG(actualData)
            let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(actualSource, 0, nil))
            XCTAssertEqual(decoded.width, frame.width)
            XCTAssertEqual(decoded.height, frame.height)
            XCTAssertEqual(decoded.colorSpace?.model, .rgb)

            let reference = try nativeJPEG(frame, properties: [kCGImageDestinationLossyCompressionQuality as String: 0.6])
            let referenceDecoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try readJPEG(reference), 0, nil))
            XCTAssertEqual(decoded.colorSpace?.name.map { $0 as String }, referenceDecoded.colorSpace?.name.map { $0 as String })
        }
        XCTAssertEqual(qualities, [60, 60])
    }
}
