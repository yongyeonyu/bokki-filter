import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Testing
import simd
@testable import BOKKIFilter

/// The BOKKI Chart screen as a camera sees it, built from the target values: corner markers on black, 24 patches in the
/// full-screen layout, through a known colour matrix, then through a perspective warp onto a darker room.
enum SyntheticChart {
    static let camera = simd_double3x3(rows: [SIMD3(0.86, 0.10, 0.02), SIMD3(0.05, 0.90, 0.05), SIMD3(0.02, 0.12, 0.80)])

    /// What the camera writes for a screen colour: the matrix on linear light, then (optionally) an S-shaped tone curve.
    static func seen(_ code: SIMD3<Double>, camera: simd_double3x3, curve: Double) -> SIMD3<Double> {
        let lit = camera * CameraCalibrationAnalysis.linear(code)
        let clipped = SIMD3(min(max(lit.x, 0), 1), min(max(lit.y, 0), 1), min(max(lit.z, 0), 1))
        var out = CameraCalibrationAnalysis.gamma(clipped)
        if curve > 0 {
            func s(_ v: Double) -> Double { v - curve * sin(2 * .pi * v) / (2 * .pi) }
            out = SIMD3(s(out.x), s(out.y), s(out.z))
        }
        return out
    }

    /// The chart screen itself, as the camera saw it face on. Display P3, origin top left.
    static func screen(aspect: Double = 2.16, short: Int = 700, camera: simd_double3x3 = SyntheticChart.camera, curve: Double = 0,
                       patchCodes: [SIMD3<Double>]? = nil) -> CGImage {
        let width = Int((aspect * Double(short)).rounded()), height = short
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        func fill(_ rect: CGRect, _ rgb: SIMD3<Double>) {
            let (r, g, b) = (UInt8((rgb.x * 255).rounded()), UInt8((rgb.y * 255).rounded()), UInt8((rgb.z * 255).rounded()))
            for y in max(0, Int(rect.minY.rounded()))..<min(height, Int(rect.maxY.rounded())) {
                for x in max(0, Int(rect.minX.rounded()))..<min(width, Int(rect.maxX.rounded())) {
                    let i = (y * width + x) * 4
                    (bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]) = (r, g, b, 255)
                }
            }
        }
        for y in 0..<height { for x in 0..<width { bytes[(y * width + x) * 4 + 3] = 255 } }
        let size = 0.06 * Double(short)
        for c in CameraCalibrationAnalysis.fiducialCentres(width: Double(width), height: Double(height)) {
            fill(CGRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size), seen(SIMD3(1, 1, 1), camera: camera, curve: curve))
        }
        for patch in ChartReference.patches {
            let rect = CameraCalibrationAnalysis.patchRect(row: patch.row, column: patch.column, layout: ChartReference.layout,
                                                           width: Double(width), height: Double(height))
            let code = patchCodes?[patch.index] ?? SIMD3(patch.p3[0], patch.p3[1], patch.p3[2])
            fill(rect, seen(code, camera: camera, curve: curve))
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }

    /// The screen pasted into a dark room as a quadrilateral (corners top left, top right, bottom right, bottom left; y down).
    static func photo(of screen: CGImage, quad: [CGPoint], size: CGSize) -> CIImage {
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = CIImage(cgImage: screen)
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: size.height - p.y) }
        filter.topLeft = point(quad[0])
        filter.topRight = point(quad[1])
        filter.bottomRight = point(quad[2])
        filter.bottomLeft = point(quad[3])
        let room = CIImage(color: CIColor(red: 0.04, green: 0.04, blue: 0.045, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!)!)
            .cropped(to: CGRect(origin: .zero, size: size))
        return filter.outputImage!.composited(over: room)
    }

    static let landscapeQuad = [CGPoint(x: 170, y: 150), CGPoint(x: 1460, y: 210), CGPoint(x: 1390, y: 860), CGPoint(x: 240, y: 790)]
    static let landscapePhoto = CGSize(width: 1600, height: 1000)
}

struct ChartReferenceTests {
    private func measure(_ image: CGImage, correctedBy matrix: [Double]?) -> (before: Double, after: Double) {
        var ci = CIImage(cgImage: image)
        if let matrix { ci = CameraColorReference.apply(matrix: matrix, to: ci) }
        let bitmap = CameraCalibrationAnalysis.Bitmap(image: ci)!
        var total = 0.0, count = 0.0
        for patch in ChartReference.patches where patch.isReliable {
            let rect = CameraCalibrationAnalysis.patchRect(row: patch.row, column: patch.column, layout: ChartReference.layout,
                                                           width: Double(image.width), height: Double(image.height))
            let got = bitmap.rgb(Int(rect.midX), Int(rect.midY))
            total += CameraCalibrationAnalysis.deltaE2000(CameraCalibrationAnalysis.lab(p3: SIMD3(patch.p3[0], patch.p3[1], patch.p3[2])),
                                                          CameraCalibrationAnalysis.lab(p3: got))
            count += 1
        }
        return (total / count, total / count)
    }

    @Test func targetsAreThe24ChartPatchesInDisplayP3() {
        let patches = ChartReference.patches
        #expect(patches.count == 24)
        #expect(patches.map(\.index) == Array(0..<24))
        #expect(patches.filter { !$0.isReliable }.count <= 3, "only a few colours fall outside Display P3")
        // The grey ramp is the last row: white first, then lighter to darker greys, nearly neutral (the published values are, to about ΔE 3).
        let greys = patches.filter { $0.row == 3 && $0.column >= 0 }.map(\.p3)
        for grey in greys { #expect(abs(grey[0] - grey[1]) < 0.04 && abs(grey[1] - grey[2]) < 0.04) }
        #expect(greys.map { $0[0] } == greys.map { $0[0] }.sorted(by: >))
        #expect(greys.first![0] > 0.85 && greys.last![0] < 0.3)
        // The same maths as the chart: a mid grey, L* 50, is about 0.47 in the sRGB curve.
        let mid = ChartReference.displayP3(lab: SIMD3(50, 0, 0))
        #expect(abs(mid.code.x - 0.466) < 0.01 && !mid.clipped)
    }

    @Test func findsTheChartAndFitsAMatrixThatCorrectsIt() throws {
        let screen = SyntheticChart.screen()
        let photo = SyntheticChart.photo(of: screen, quad: SyntheticChart.landscapeQuad, size: SyntheticChart.landscapePhoto)
        let fit = try ChartReference.fit(image: photo, properties: [:])
        let seen = measure(screen, correctedBy: nil)
        let corrected = measure(screen, correctedBy: fit.reference.matrix)
        print("CHART-FIT plain: before \(fit.averageBefore) after \(fit.averageAfter) max \(fit.maxAfter) aspect \(fit.aspect); on the unwarped screen: \(seen.before) -> \(corrected.after)")
        #expect(fit.averageBefore > 3)
        #expect(fit.averageAfter < 1.5)
        #expect(corrected.after < seen.before * 0.3)
        #expect(!fit.reference.appliedToPixels)
        #expect(fit.reference.chartID == "cc24_after2014")
        #expect(fit.reference.deviceModel == "unknown" && fit.reference.cameraID == "unknown")
        // The matrix undoes the camera's.
        let m = fit.reference.matrix
        let product = simd_double3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])]) * SyntheticChart.camera
        for r in 0..<3 { for c in 0..<3 { #expect(abs(product[c][r] - (r == c ? 1 : 0)) < 0.06, "row \(r) column \(c)") } }
    }

    @Test func aToneCurvedPhotoStillFitsAndIsStillMeasured() throws {
        let screen = SyntheticChart.screen(curve: 0.35)
        let photo = SyntheticChart.photo(of: screen, quad: SyntheticChart.landscapeQuad, size: SyntheticChart.landscapePhoto)
        let fit = try ChartReference.fit(image: photo, properties: [:])
        print("CHART-FIT tone curve 0.35: before \(fit.averageBefore) after \(fit.averageAfter) max \(fit.maxAfter)")
        #expect(fit.averageAfter < fit.averageBefore * ChartReference.requiredImprovement)
        #expect(fit.averageAfter <= ChartReference.maxAverageAfter)
    }

    @Test func aPhoneHeldUprightIsReadToo() throws {
        let screen = SyntheticChart.screen()
        // Portrait photo: the chart turned a quarter, as the screen is when the phone stands.
        let quad = [CGPoint(x: 850, y: 150), CGPoint(x: 780, y: 1500), CGPoint(x: 180, y: 1440), CGPoint(x: 140, y: 200)]
        let photo = SyntheticChart.photo(of: screen, quad: quad, size: CGSize(width: 1000, height: 1600))
        let fit = try ChartReference.fit(image: photo, properties: [:])
        print("CHART-FIT portrait: before \(fit.averageBefore) after \(fit.averageAfter)")
        #expect(fit.averageAfter < 1.5)
    }

    @Test func otherScreenShapesAreFound() throws {
        for aspect in [1.43, 1.78, 2.0] {
            let screen = SyntheticChart.screen(aspect: aspect)
            let photo = SyntheticChart.photo(of: screen, quad: SyntheticChart.landscapeQuad, size: SyntheticChart.landscapePhoto)
            let fit = try ChartReference.fit(image: photo, properties: [:])
            print("CHART-FIT aspect \(aspect): found \(fit.aspect), after \(fit.averageAfter)")
            #expect(fit.averageAfter < 2.5, "aspect \(aspect)")
        }
    }

    @Test func theDeviceComesFromTheExif() throws {
        let screen = SyntheticChart.screen()
        let photo = SyntheticChart.photo(of: screen, quad: SyntheticChart.landscapeQuad, size: SyntheticChart.landscapePhoto)
        let properties: [String: Any] = [
            kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFModel as String: "iPhone 99"],
            kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifLensModel as String: "Back Camera"],
        ]
        let fit = try ChartReference.fit(image: photo, properties: properties)
        #expect(fit.reference.deviceModel == "iPhone 99")
        #expect(fit.reference.cameraID == "Back Camera")
    }

    @Test func aFileOfTheChartIsFoundThroughItsData() throws {
        let screen = SyntheticChart.screen()
        let photo = SyntheticChart.photo(of: screen, quad: SyntheticChart.landscapeQuad, size: SyntheticChart.landscapePhoto)
        let data = try #require(CIContext().jpegRepresentation(of: photo, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!))
        let fit = try ChartReference.fit(photoData: data)
        print("CHART-FIT jpeg: before \(fit.averageBefore) after \(fit.averageAfter)")
        #expect(fit.averageAfter < 2)
    }

    @Test func picturesWithoutAChartAreRejected() throws {
        let size = SyntheticChart.landscapePhoto
        // A smooth picture.
        let gradient = CIImage(color: CIColor(red: 0.2, green: 0.5, blue: 0.7)).cropped(to: CGRect(origin: .zero, size: size))
            .applyingFilter("CILinearGradient", parameters: ["inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 1600, y: 1000),
                                                              "inputColor0": CIColor(red: 0.9, green: 0.4, blue: 0.1), "inputColor1": CIColor(red: 0.1, green: 0.3, blue: 0.8)])
            .cropped(to: CGRect(origin: .zero, size: size))
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: gradient) }
        // Four bright squares at the corners of a busy picture: the markers are there, the chart is not.
        var bytes = [UInt8](repeating: 0, count: 800 * 500 * 4)
        var seed: UInt32 = 7
        for i in 0..<(800 * 500) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let v = UInt8(truncatingIfNeeded: seed >> 24) / 3
            (bytes[i * 4], bytes[i * 4 + 1], bytes[i * 4 + 2], bytes[i * 4 + 3]) = (v, v &+ 10, v &+ 20, 255)
        }
        for (x0, y0) in [(10, 10), (770, 10), (770, 470), (10, 470)] {
            for y in y0..<(y0 + 20) { for x in x0..<(x0 + 20) { for c in 0..<3 { bytes[(y * 800 + x) * 4 + c] = 255 } } }
        }
        let noisy = CGImage(width: 800, height: 500, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 3200,
                            space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                            provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: CIImage(cgImage: noisy)) }
        // The right layout with the wrong colours (every patch the same grey) is no chart either.
        let flat = SyntheticChart.screen(patchCodes: Array(repeating: SIMD3(0.5, 0.5, 0.5), count: 24))
        let flatPhoto = SyntheticChart.photo(of: flat, quad: SyntheticChart.landscapeQuad, size: size)
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: flatPhoto) }
        // Patches in a shuffled order: found, but not reliable.
        let shuffled = (0..<24).map { index -> SIMD3<Double> in
            let patch = ChartReference.patches[(index * 7 + 3) % 24]
            return SIMD3(patch.p3[0], patch.p3[1], patch.p3[2])
        }
        let shuffledPhoto = SyntheticChart.photo(of: SyntheticChart.screen(patchCodes: shuffled), quad: SyntheticChart.landscapeQuad, size: size)
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: shuffledPhoto) }
    }

    @Test func failuresSayWhatToDoInEnglish() {
        for failure in [ChartReference.Failure.notFound, .notTrusted(before: 9, after: 9), .unreadable] {
            let text = failure.errorDescription ?? ""
            #expect(!text.isEmpty && text.allSatisfy { $0.isASCII })
        }
    }
}
