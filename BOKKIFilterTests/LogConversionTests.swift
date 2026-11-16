import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import Testing
@testable import BOKKIFilter

struct LogConversionTests {
    // MARK: Apple Log curve

    @Test func decodeAtKnownPoints() {
        #expect(abs(AppleLogCurve.decode(AppleLogCurve.delta) - (1 - AppleLogCurve.beta)) < 1e-9)
        #expect(AppleLogCurve.decode(-0.1) == AppleLogCurve.r0)
        #expect(abs(AppleLogCurve.decode(0) - AppleLogCurve.r0) < 1e-12)
    }

    @Test func bothBranchesMeetAtTheJoin() {
        let pt = AppleLogCurve.pt
        let below = (pt / AppleLogCurve.c).squareRoot() + AppleLogCurve.r0
        let above = pow(2, (pt - AppleLogCurve.delta) / AppleLogCurve.gamma) - AppleLogCurve.beta
        #expect(abs(below - AppleLogCurve.rt) < 1e-6)
        #expect(abs(above - AppleLogCurve.rt) < 1e-6)
        #expect(abs(below - above) < 1e-6)
    }

    @Test func decodeRisesOverTheWholeRange() {
        var last = -Double.infinity
        for index in 0...1000 {
            let value = AppleLogCurve.decode(Double(index) / 1000)
            #expect(value.isFinite)
            #expect(value > last)
            last = value
        }
    }

    @Test func midGreyRoundTrips() {
        let encoded = AppleLogCurve.encode(0.18)
        #expect(encoded > 0.45 && encoded < 0.53)
        #expect(abs(AppleLogCurve.decode(encoded) - 0.18) < 1e-9)
        for r in [0.0, 0.005, 0.01, 0.05, 0.5, 1, 4] {
            #expect(abs(AppleLogCurve.decode(AppleLogCurve.encode(r)) - r) < 1e-9)
        }
    }

    @Test func renderingCompressesHighlightsWithoutClipping() {
        #expect(AppleLogCurve.render(0.18) == 0.18)
        #expect(AppleLogCurve.render(1) < 1)
        #expect(AppleLogCurve.render(12) < 1)
        #expect(AppleLogCurve.render(2) > AppleLogCurve.render(1))
    }

    // MARK: Detection

    @Test func detectsTheRealTags() {
        #expect(LogDetection.kind(ofTransferFunction: kCVImageBufferLogTransferFunction_AppleLog as String) == .appleLog)
        #expect(LogDetection.kind(ofTransferFunction: kCMFormatDescriptionLogTransferFunction_AppleLog as String) == .appleLog)
        #expect(LogDetection.kind(ofTransferFunction: "com.apple.rec2020.apple-log") == .appleLog)
        #expect(LogDetection.kind(ofTransferFunction: kCVImageBufferLogTransferFunction_AppleLog2 as String) == .appleLog2)
    }

    @Test func ignoresEverythingElse() {
        #expect(LogDetection.kind(ofTransferFunction: nil) == nil)
        #expect(LogDetection.kind(ofTransferFunction: "") == nil)
        #expect(LogDetection.kind(ofTransferFunction: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) == nil)
        #expect(LogDetection.kind(ofTransferFunction: kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String) == nil)
        #expect(LogDetection.kind(ofTransferFunction: kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String) == nil)
    }

    @Test func detectsFromAFormatDescription() throws {
        func description(_ extensions: [String: Any]) throws -> CMFormatDescription {
            var made: CMFormatDescription?
            CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_HEVC, width: 64, height: 64,
                                           extensions: extensions as CFDictionary, formatDescriptionOut: &made)
            return try #require(made)
        }
        let log = try description([kCMFormatDescriptionExtension_LogTransferFunction as String: kCMFormatDescriptionLogTransferFunction_AppleLog as String])
        #expect(LogDetection.kind(of: log) == .appleLog)
        let plain = try description([:])
        #expect(LogDetection.kind(of: plain) == nil)
        #expect(LogDetection.conversion(for: .appleLog) != nil)
        #expect(LogDetection.conversion(for: .appleLog2) != nil)
    }

    // MARK: Conversion

    private static let space = DLogConversion.videoRec709!
    private static let context = CIContext()

    /// Grey pixels with the given stored values, rendered after `step`, read back as stored values.
    private static func run(_ values: [Float], _ step: (CIImage) -> CIImage) -> [Float] {
        var input: [Float] = []
        for v in values { input += [v, v, v, 1] }
        let image = CIImage(bitmapData: Data(bytes: input, count: input.count * 4), bytesPerRow: values.count * 16,
                            size: CGSize(width: values.count, height: 1), format: .RGBAf, colorSpace: space)
        var out = [Float](repeating: 0, count: input.count)
        context.render(step(image), toBitmap: &out, rowBytes: values.count * 16,
                       bounds: CGRect(x: 0, y: 0, width: values.count, height: 1), format: .RGBAf, colorSpace: space)
        return stride(from: 0, to: out.count, by: 4).map { out[$0] }
    }

    @Test func appleLogGreyRampRisesAndStaysFinite() throws {
        let conversion = try #require(DLogConversion.appleLog)
        let ramp = (0...64).map { Float($0) / 64 }
        let out = Self.run(ramp) { conversion.apply(to: $0) }
        for (index, value) in out.enumerated() {
            #expect(value.isFinite)
            if index > 0 { #expect(value >= out[index - 1] - 1e-4) }
        }
        #expect(out.last! > out.first!)
    }

    @Test func appleLogMidGreyLandsNearDisplayMidGrey() throws {
        let conversion = try #require(DLogConversion.appleLog)
        let grey = Float(AppleLogCurve.encode(0.18))
        let out = Self.run([grey]) { conversion.apply(to: $0) }[0]
        #expect(out > 0.35 && out < 0.55, "mid grey came out at \(out)")
    }

    /// The code `action6` ran before the second curve stage existed, kept here as the reference.
    private static func oldApply(_ conversion: DLogConversion, to image: CIImage) -> CIImage {
        let count = conversion.curves[0].count
        var table: [Float] = []
        for index in 0..<count { for channel in 0..<3 { table.append(conversion.curves[channel][index]) } }
        let straight = image.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": table.withUnsafeBytes { Data($0) },
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputColorSpace": space,
        ])
        let m = conversion.matrix
        return straight.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(m[0]), y: CGFloat(m[1]), z: CGFloat(m[2]), w: 0),
            "inputGVector": CIVector(x: CGFloat(m[3]), y: CGFloat(m[4]), z: CGFloat(m[5]), w: 0),
            "inputBVector": CIVector(x: CGFloat(m[6]), y: CGFloat(m[7]), z: CGFloat(m[8]), w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
    }

    @Test func action6IsUnchanged() throws {
        let conversion = try #require(DLogConversion.action6)
        #expect(conversion.outputCurves == nil)
        let ramp = (0...32).map { Float($0) / 32 }
        let now = Self.run(ramp) { conversion.apply(to: $0) }
        let before = Self.run(ramp) { Self.oldApply(conversion, to: $0) }
        #expect(now == before)
    }
}
