import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// Timings of the photo pipeline, for comparing before and after a change on the same simulator. Off unless the test runner gets
/// `BOKKI_PERF=1` (pass `TEST_RUNNER_BOKKI_PERF=1` to xcodebuild); the numbers go to `BOKKI_PERF_FILE`'s folder, one line each.
@Suite(.serialized)
struct PhotoReviewPerfTests {
    static var enabled: Bool { ProcessInfo.processInfo.environment["BOKKI_PERF"] == "1" }
    private static var outputURL: URL {
        let tag = ProcessInfo.processInfo.environment["BOKKI_PERF_TAG"] ?? "run"
        return URL(fileURLWithPath: "/Volumes/BOKKIFilterWork/tmp/photo-review-perf-\(tag).txt")
    }

    private static func note(_ key: String, _ value: Double) {
        let line = "\(key) \(String(format: "%.1f", value))\n"
        if let handle = try? FileHandle(forWritingTo: outputURL) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: outputURL, atomically: true, encoding: .utf8)
        }
    }

    private static func milliseconds(_ block: () async throws -> Void) async rethrows -> Double {
        let start = DispatchTime.now().uptimeNanoseconds
        try await block()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
    }

    /// A JPEG of `width` x `height`: a gradient with scattered small boxes, so that it is not trivially small to decode.
    static func bigJPEG(width: Int, height: Int) throws -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let gradient = try #require(CGGradient(colorsSpace: space, colors: [CGColor(red: 0.1, green: 0.2, blue: 0.5, alpha: 1),
                                                                            CGColor(red: 0.9, green: 0.7, blue: 0.4, alpha: 1)] as CFArray,
                                              locations: [0, 1]))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        var seed: UInt64 = 7
        func next() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((seed >> 33) & 0xFFFF) / 65535
        }
        for _ in 0..<4000 {
            context.setFillColor(CGColor(red: next(), green: next(), blue: next(), alpha: 1))
            context.fill(CGRect(x: next() * CGFloat(width), y: next() * CGFloat(height), width: 20 + next() * 200, height: 20 + next() * 200))
        }
        let image = try #require(context.makeImage())
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test(.enabled(if: PhotoReviewPerfTests.enabled)) func photoTimings() async throws {
        let looks = FilterEngine.loadLooks()
        let engine = FilterEngine()
        await engine.warmUp()
        for (name, width, height) in [("12mp", 4032, 3024), ("48mp", 8064, 6048)] {
            let data = try Self.bigJPEG(width: width, height: height)
            Self.note("\(name)_bytes", Double(data.count))
            var loaded: FilterEngine.Photo?
            Self.note("\(name)_open_ms", await Self.milliseconds { loaded = await engine.load(data) })
            let photo = try #require(loaded)
            let plain = looks[0], look = looks[1]
            Self.note("\(name)_preview_original_ms", await Self.milliseconds { _ = await engine.preview(photo, look: plain)?.cgImage?.dataProvider?.data })
            Self.note("\(name)_preview_first_ms", await Self.milliseconds { _ = await engine.preview(photo, look: look)?.cgImage?.dataProvider?.data })
            Self.note("\(name)_preview_again_ms", await Self.milliseconds { _ = await engine.preview(photo, look: look, intensity: 0.7)?.cgImage?.dataProvider?.data })
            Self.note("\(name)_thumbnails_all_ms", await Self.milliseconds {
                for look in looks { _ = await engine.thumbnail(photo, look: look)?.cgImage?.dataProvider?.data }
            })
            Self.note("\(name)_thumbnails_again_ms", await Self.milliseconds {
                for look in looks { _ = await engine.thumbnail(photo, look: look)?.cgImage?.dataProvider?.data }
            })
            Self.note("\(name)_scopes_ms", await Self.milliseconds { _ = await engine.scopes(photo, look: look, intensity: 1) })
            Self.note("\(name)_scopes_again_ms", await Self.milliseconds { _ = await engine.scopes(photo, look: look, intensity: 0.6) })
            Self.note("\(name)_tone_photo_ms", await Self.milliseconds { _ = ToneMeasure.photo(data: data, correction: nil) })
            Self.note("\(name)_export_ms", try await Self.milliseconds {
                let url = try await engine.export(photo, look: look)
                ExportFiles.discard(url)
            })
        }
    }

    @Test(.enabled(if: PhotoReviewPerfTests.enabled)) func movieToneTiming() async throws {
        let clip = try await TestClip.make()
        defer { try? FileManager.default.removeItem(at: clip) }
        Self.note("tone_movie_ms", await Self.milliseconds { _ = await ToneMeasure.movie(url: clip, correction: nil, conversion: nil) })
        Self.note("tone_movie_again_ms", await Self.milliseconds { _ = await ToneMeasure.movie(url: clip, correction: nil, conversion: nil) })
    }
}
