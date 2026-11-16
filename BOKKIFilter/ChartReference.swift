import AVFoundation
import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import Foundation
import ImageIO
import simd

/// A "reference shot": a photo (or a movie's poster frame) of the BOKKI Chart screen showing the corner markers and the
/// 24 ColorChecker patches. The chart is found with BOKKI CAM's own analysis (`CameraCalibrationAnalysis`), and a colour
/// matrix is fitted from what the camera saw against what the screen showed, exactly as a calibration run does, only from
/// one developed photo instead of RAW flats. The matrix is a `CameraColorReference` with `appliedToPixels = false`.
///
/// Targets: `ChartTargets.json` holds the 24 CIE L*a*b* (D50) values of `cc24_after2014`, copied from BOKKI Color's
/// `Resources/Charts/cc24_after2014.json` (X-Rite 2016 values, via colour-science, BSD-3-Clause). They are turned into the
/// Display P3 codes the Chart app draws with the same maths as its `ColorSpec.lab` (Bradford D50 to D65, P3 primaries).
enum ChartReference {
    /// What a trustworthy detection found.
    struct Fit: Sendable, Equatable {
        let reference: CameraColorReference
        /// Average ΔE2000 over the readable patches before and after the matrix.
        let averageBefore: Double
        let averageAfter: Double
        let maxAfter: Double
        /// Long side over short side of the screen, as found.
        let aspect: Double
    }

    enum Failure: Error, Equatable, LocalizedError {
        /// The picture has no four corner markers on a dark ground, or the targets are missing.
        case notFound
        /// A chart seems to be there, but the fit is not good enough to rely on.
        case notTrusted(before: Double, after: Double)
        case unreadable

        var errorDescription: String? {
            switch self {
            case .unreadable: "This picture could not be read."
            case .notFound: "No BOKKI Chart was found. Fill the frame with the whole chart screen."
            case .notTrusted: "The chart could not be read reliably. Hold the camera level, keep the screen sharp and avoid glare."
            }
        }
    }

    // MARK: Trust

    /// Average ΔE2000 after the fit must stay at or under this. The scale: ΔE2000 near 1 is just noticeable, 2 to 3 is a
    /// small difference side by side, 5 and more is plain to see. A 3×3 matrix on a developed photo (tone curve and all)
    /// cannot reach a perfect fit, so the line sits at 8; with the patches misplaced, the wrong way round, or not there at
    /// all, a fit stays far above it (random and non-chart pictures land at 20 and more).
    static let maxAverageAfter = 8.0
    /// The fit has to remove at least a tenth of the error: after must be under 0.9 × before.
    static let requiredImprovement = 0.9
    /// No single patch may stay worse than this after the fit.
    static let maxPatchAfter = 20.0
    /// Measured luminance must follow the chart's own, patch by patch (Pearson correlation): the grey ramp and the
    /// colours must come in the right places.
    static let minLuminanceCorrelation = 0.9
    /// Row sums of the matrix (what white becomes) outside this range mean a fit that would wreck the exposure.
    static let rowSumRange = 0.3...3.5
    /// The longest side of the picture the analysis reads.
    static let analysisSide = 1400.0

    static let layout = CalibrationLayout(rows: 4, columns: 6, marginFraction: 0.1, gapFraction: 0.15, fiducials: true,
                                          orientation: "landscape")
    static let chartID = CalibrationProtocol.defaultChartID

    // MARK: Targets

    private struct TargetFile: Decodable {
        struct Patch: Decodable { let name: String; let lab: [Double] }
        let id: String
        let patches: [Patch]
    }

    private final class BundleToken {}

    /// The 24 patches with the Display P3 codes the chart draws. Patches the screen cannot show (outside Display P3) are
    /// marked `clipped`, and then neither fitted nor scored.
    static let patches: [CalibrationPatch] = {
        guard let url = Bundle(for: BundleToken.self).url(forResource: "ChartTargets", withExtension: "json"),
              let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(TargetFile.self, from: data) else { return [] }
        return file.patches.enumerated().map { index, patch in
            let (code, clipped) = displayP3(lab: SIMD3(patch.lab[0], patch.lab[1], patch.lab[2]))
            return CalibrationPatch(index: index, name: patch.name, row: index / layout.columns, column: index % layout.columns,
                                    p3: [code.x, code.y, code.z], lab: patch.lab, clipped: clipped ? true : nil)
        }
    }()

    /// The chart's colour maths: L*a*b* (D50) to XYZ, Bradford to D65, linear Display P3, then the sRGB curve.
    static func displayP3(lab: SIMD3<Double>) -> (code: SIMD3<Double>, clipped: Bool) {
        let d50 = SIMD2(0.3457, 0.3585), d65 = SIMD2(0.3127, 0.3290)
        func xyz(_ xy: SIMD2<Double>) -> SIMD3<Double> { SIMD3(xy.x / xy.y, 1, (1 - xy.x - xy.y) / xy.y) }
        let white = xyz(d50)
        let fy = (lab.x + 16) / 116, fx = fy + lab.y / 500, fz = fy - lab.z / 200
        let e = 216.0 / 24389.0, k = 24389.0 / 27.0
        func inverse(_ t: Double) -> Double { t * t * t > e ? t * t * t : (116 * t - 16) / k }
        let yr = lab.x > k * e ? fy * fy * fy : lab.x / k
        let source = SIMD3(inverse(fx) * white.x, yr * white.y, inverse(fz) * white.z)

        let bradford = simd_double3x3(rows: [SIMD3(0.8951, 0.2664, -0.1614), SIMD3(-0.7502, 1.7135, 0.0367), SIMD3(0.0389, -0.0685, 1.0296)])
        let scale = (bradford * xyz(d65)) / (bradford * xyz(d50))
        let adapt = bradford.inverse * simd_double3x3(diagonal: scale) * bradford

        func primary(_ xy: SIMD2<Double>) -> SIMD3<Double> { xyz(xy) }
        let columns = simd_double3x3(columns: (primary(SIMD2(0.680, 0.320)), primary(SIMD2(0.265, 0.690)), primary(SIMD2(0.150, 0.060))))
        let weights = columns.inverse * xyz(d65)
        let p3ToXYZ = columns * simd_double3x3(diagonal: weights)

        let linear = p3ToXYZ.inverse * (adapt * source)
        let clipped = linear.min() < -0.002 || linear.max() > 1.002
        func encode(_ v: Double) -> Double {
            let c = min(max(v, 0), 1)
            return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        return (SIMD3(encode(linear.x), encode(linear.y), encode(linear.z)), clipped)
    }

    // MARK: Fit

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// A developed photo file (HEIC, JPEG, PNG, ...), its orientation applied. The device is read from its EXIF.
    static func fit(photoData: Data) throws -> Fit {
        guard let image = CIImage(data: photoData, options: [.applyOrientationProperty: true]) else { throw Failure.unreadable }
        let properties = CGImageSourceCreateWithData(photoData as CFData, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [String: Any] ?? [:]
        return try fit(image: image, properties: properties)
    }

    /// `image` is upright and may be any size; it is read at about 1400 px. `properties` is the file's ImageIO dictionary,
    /// where the camera model and lens name come from; without them both read "unknown".
    static func fit(image: CIImage, properties: [String: Any] = [:], createdAt: Date = Date()) throws -> Fit {
        let targets = patches
        guard targets.count == 24 else { throw Failure.notFound }
        let long = max(image.extent.width, image.extent.height)
        guard long > 0, !image.extent.isInfinite else { throw Failure.unreadable }
        let k = min(1, analysisSide / long)
        let reduced = k < 1 ? image.transformed(by: CGAffineTransform(scaleX: k, y: k)) : image
        guard let bitmap = CameraCalibrationAnalysis.Bitmap(image: reduced, context: context) else { throw Failure.unreadable }
        let found: [SIMD2<Double>]
        do { found = try CameraCalibrationAnalysis.findFiducials(in: bitmap) } catch { throw Failure.notFound }

        // The screen's shape is not known, and the camera may sit at any turn: try each, and keep the one whose patches fit best.
        var best: (score: Double, aspect: Double, values: [SIMD3<Double>])?
        func attempt(aspect: Double) {
            let canvas = SIMD2(aspect * 1000, 1000)
            let screen = CameraCalibrationAnalysis.fiducialCentres(width: canvas.x, height: canvas.y)
            for turn in 0..<4 {
                let corners = (0..<4).map { found[($0 + turn) % 4] }
                guard let h = CameraCalibrationAnalysis.homography(from: screen, to: corners) else { continue }
                let values = CameraCalibrationAnalysis.samplePatches(in: bitmap, homography: h, layout: layout, patches: targets, canvas: canvas)
                guard let score = score(values) else { continue }
                if best == nil || score < best!.score { best = (score, aspect, values) }
            }
        }
        // The patch positions hardly move with the shape (margins are fractions of the short side), so a few shapes do.
        for step in 0...6 { attempt(aspect: 1.3 + 0.15 * Double(step)) }
        if let coarse = best?.aspect {
            for offset in [-0.05, 0.05] { attempt(aspect: coarse + offset) }
        }
        guard let chosen = best else { throw Failure.notFound }

        let device = (properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any])?[kCGImagePropertyTIFFModel as String] as? String
        let lens = (properties[kCGImagePropertyExifDictionary as String] as? [String: Any])?[kCGImagePropertyExifLensModel as String] as? String
        let display = CalibrationDisplayInfo(brightnessLocked: false, widthPx: Int((chosen.aspect * 1000).rounded()), heightPx: 1000)
        guard let profile = CameraCalibrationProfile.fit(
            measured: chosen.values, patches: targets, deviceModel: device ?? "unknown", cameraID: lens ?? "unknown",
            chartID: chartID, checkerDevice: "reference shot", display: display, sensorFields: [:], now: createdAt) else { throw Failure.notFound }
        return try trusted(profile, measured: chosen.values, patches: targets, aspect: chosen.aspect, createdAt: createdAt)
    }

    /// A video's poster frame, read the same way. The model comes from the movie's own metadata when it has one.
    static func fit(videoAt url: URL) async throws -> Fit {
        let poster: Data
        do { poster = try await VideoFilter.poster(url, side: analysisSide) } catch { throw Failure.unreadable }
        guard let image = CIImage(data: poster) else { throw Failure.unreadable }
        var properties: [String: Any] = [:]
        let items = (try? await AVURLAsset(url: url).load(.metadata)) ?? []
        if let model = items.first(where: { $0.commonKey == .commonKeyModel }), let name = try? await model.load(.stringValue) {
            properties[kCGImagePropertyTIFFDictionary as String] = [kCGImagePropertyTIFFModel as String: name]
        }
        return try fit(image: image, properties: properties)
    }

    /// Mean ΔE2000 after a least-squares matrix over the readable patches; nil when no matrix can be fitted.
    private static func score(_ values: [SIMD3<Double>]) -> Double? {
        let kept = zip(patches, values).filter { $0.0.isReliable }
        let targets = kept.map { SIMD3($0.0.p3[0], $0.0.p3[1], $0.0.p3[2]) }
        let measured = kept.map(\.1)
        guard let m = CameraCalibrationAnalysis.fitMatrix(measured: measured, target: targets) else { return nil }
        let total = zip(measured, targets).reduce(0.0) { sum, pair in
            let corrected = CameraCalibrationAnalysis.gamma(m * CameraCalibrationAnalysis.linear(pair.0))
            return sum + CameraCalibrationAnalysis.deltaE2000(CameraCalibrationAnalysis.lab(p3: pair.1), CameraCalibrationAnalysis.lab(p3: corrected))
        }
        return total / Double(max(kept.count, 1))
    }

    /// The decision: every test below has to pass.
    private static func trusted(_ profile: CameraCalibrationProfile, measured: [SIMD3<Double>], patches: [CalibrationPatch],
                                aspect: Double, createdAt: Date) throws -> Fit {
        let before = profile.averageDeltaEBefore, after = profile.averageDeltaEAfter
        let kept = zip(patches, measured).filter { $0.0.isReliable }
        func luminance(_ code: SIMD3<Double>) -> Double {
            CameraCalibrationAnalysis.luminanceOf(CameraCalibrationAnalysis.linear(code))
        }
        let target: [Double] = kept.map { luminance(SIMD3($0.0.p3[0], $0.0.p3[1], $0.0.p3[2])) }
        let seen: [Double] = kept.map { luminance($0.1) }
        let m = profile.matrix
        let rowSums: [Double] = (0..<3).map { row in m[row * 3] + m[row * 3 + 1] + m[row * 3 + 2] }
        guard after.isFinite, after <= maxAverageAfter, after <= before * requiredImprovement, profile.maxDeltaEAfter <= maxPatchAfter,
              correlation(target, seen) >= minLuminanceCorrelation, profile.matrix.allSatisfy(\.isFinite),
              rowSums.allSatisfy({ rowSumRange.contains($0) }) else { throw Failure.notTrusted(before: before, after: after) }
        let reference = CameraColorReference(matrix: profile.matrix, chartID: chartID, focus: nil, deviceModel: profile.deviceModel,
                                             cameraID: profile.cameraID, createdAt: createdAt, appliedToPixels: false)
        return Fit(reference: reference, averageBefore: before, averageAfter: after, maxAfter: profile.maxDeltaEAfter, aspect: aspect)
    }

    private static func correlation(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, a.count > 2 else { return 0 }
        let ma = a.reduce(0, +) / Double(a.count), mb = b.reduce(0, +) / Double(b.count)
        var cov = 0.0, va = 0.0, vb = 0.0
        for (x, y) in zip(a, b) {
            cov += (x - ma) * (y - mb)
            va += (x - ma) * (x - ma)
            vb += (y - mb) * (y - mb)
        }
        return va > 0 && vb > 0 ? cov / sqrt(va * vb) : 0
    }
}
