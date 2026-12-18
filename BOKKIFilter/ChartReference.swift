import AVFoundation
import BokkiEncoderCore
import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import Foundation
import ImageIO
import simd
import Vision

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
    /// cannot reach a perfect fit, so the line sits at 6; with the patches misplaced, the wrong way round, or not there at
    /// all, a fit stays far above it (random and non-chart pictures land at 20 and more).
    static let maxAverageAfter = 6.0
    /// Patches that can be used: shown by the screen as defined and not blown out in the photo (no channel above
    /// `clipLevel`). At least this many of the 24 have to be left.
    static let minReliablePatches = 18
    static let clipLevel = 0.98
    /// The corner markers must make a convex quadrilateral covering at least this share of the frame, with no side
    /// more than `maxSideRatio` times another.
    static let minQuadArea = 0.05
    static let maxSideRatio = 4.0
    /// The fit has to remove at least a tenth of the error: after must be under 0.9 × before.
    static let requiredImprovement = 0.9
    /// No single patch may stay worse than this after the fit.
    static let maxPatchAfter = 20.0
    /// Measured luminance must follow the chart's own, patch by patch (Pearson correlation): the grey ramp and the
    /// colours must come in the right places.
    static let minLuminanceCorrelation = 0.9
    /// Row sums of the matrix (what white becomes) outside this range mean a fit that would wreck the exposure. The
    /// matrix carries no overall gain (see `solve`), so a good one stays near 1.
    static let rowSumRange = 0.8...1.25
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
        guard quadIsSane(found, width: Double(bitmap.width), height: Double(bitmap.height)) else { throw Failure.notFound }

        // The screen's shape is not known, and the camera may sit at any turn: try each, and keep the one whose patches fit best.
        var best: (score: Double, aspect: Double, values: [SIMD3<Double>])?
        var tooFewPatches = false
        func attempt(aspect: Double) {
            let canvas = SIMD2(aspect * 1000, 1000)
            let screen = CameraCalibrationAnalysis.fiducialCentres(width: canvas.x, height: canvas.y)
            for turn in 0..<4 {
                let corners = (0..<4).map { found[($0 + turn) % 4] }
                guard let h = CameraCalibrationAnalysis.homography(from: screen, to: corners),
                      homographyIsUsable(h, canvas: canvas, width: Double(bitmap.width), height: Double(bitmap.height)) else { continue }
                let values = CameraCalibrationAnalysis.samplePatches(in: bitmap, homography: h, layout: layout, patches: targets, canvas: canvas)
                guard let solution = solve(values) else { tooFewPatches = true; continue }
                let score = solution.after
                if best == nil || score < best!.score { best = (score, aspect, values) }
            }
        }
        // The patch positions hardly move with the shape (margins are fractions of the short side), so a few shapes do.
        for step in 0...6 { attempt(aspect: 1.3 + 0.15 * Double(step)) }
        if let coarse = best?.aspect {
            for offset in [-0.05, 0.05] { attempt(aspect: coarse + offset) }
        }
        guard let chosen = best else { throw tooFewPatches ? Failure.notTrusted(before: 0, after: 0) : Failure.notFound }

        let device = (properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any])?[kCGImagePropertyTIFFModel as String] as? String
        let lens = (properties[kCGImagePropertyExifDictionary as String] as? [String: Any])?[kCGImagePropertyExifLensModel as String] as? String
        guard let solution = solve(chosen.values) else { throw Failure.notTrusted(before: 0, after: 0) }
        return try trusted(solution, deviceModel: ColorReferences.shortened(device ?? "unknown"),
                           cameraID: ColorReferences.shortened(lens ?? "unknown"), aspect: chosen.aspect, createdAt: createdAt)
    }

    // MARK: Geometry

    /// The four marker centres (in order around the screen) as a usable quadrilateral: finite, convex, big enough in the
    /// frame, and not squeezed to a sliver.
    static func quadIsSane(_ corners: [SIMD2<Double>], width: Double, height: Double) -> Bool {
        guard corners.count == 4, width > 0, height > 0, corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return false }
        var sign = 0.0, area = 0.0
        var shortest = Double.infinity, longest = 0.0
        for i in 0..<4 {
            let a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            guard cross != 0, sign == 0 || (cross > 0) == (sign > 0) else { return false }
            sign = cross
            area += a.x * b.y - b.x * a.y
            let side = simd_length(b - a)
            shortest = min(shortest, side)
            longest = max(longest, side)
        }
        return shortest > 0 && abs(area) / 2 >= minQuadArea * width * height && longest / shortest <= maxSideRatio
    }

    /// A homography that sends the whole screen canvas to finite points in front of the camera, so no sample point is
    /// not-a-number or far outside the picture (which would trap when turned into a pixel position).
    private static func homographyIsUsable(_ h: [Double], canvas: SIMD2<Double>, width: Double, height: Double) -> Bool {
        guard h.count == 9, h.allSatisfy(\.isFinite) else { return false }
        for p in [SIMD2(0.0, 0.0), SIMD2(canvas.x, 0), SIMD2(canvas.x, canvas.y), SIMD2(0, canvas.y)] {
            let w = h[6] * p.x + h[7] * p.y + h[8]
            guard w.isFinite, w > 1e-9 else { return false }
            let x = (h[0] * p.x + h[1] * p.y + h[2]) / w, y = (h[3] * p.x + h[4] * p.y + h[5]) / w
            guard x.isFinite, y.isFinite, abs(x) < width * 4, abs(y) < height * 4 else { return false }
        }
        return true
    }

    /// A video's poster frame, read the same way. The model comes from the movie's own metadata when it has one.
    static func fit(videoAt url: URL) async throws -> Fit {
        let poster: Data
        do { poster = try await VideoFilter.poster(url, side: analysisSide) } catch { throw Failure.unreadable }
        guard let image = CIImage(data: poster) else { throw Failure.unreadable }
        return try await fit(frame: image, ofVideoAt: url)
    }

    /// A frame of the movie that is already decoded (the open movie's poster), with the model from the movie's metadata.
    static func fit(frame image: CIImage, ofVideoAt url: URL) async throws -> Fit {
        var properties: [String: Any] = [:]
        let items = (try? await AVURLAsset(url: url).load(.metadata)) ?? []
        if let model = items.first(where: { $0.commonKey == .commonKeyModel }), let name = try? await model.load(.stringValue) {
            properties[kCGImagePropertyTIFFDictionary as String] = [kCGImagePropertyTIFFModel as String: name]
        }
        return try fit(image: image, properties: properties)
    }

    /// What the matrix fit found for one reading of the 24 patches.
    struct Solution {
        /// The matrix to keep: weighted ridge fit, then scaled so the neutral patches keep their measured luminance.
        let matrix: simd_double3x3
        let before: Double
        /// ΔE2000 after the fit as it left the least squares, before the gain was taken out: the quality of the colour fit,
        /// not of the exposure the reference shot happened to have.
        let after: Double
        let maxAfter: Double
        let used: Int
        let target: [Double]
        let seen: [Double]
    }

    /// Fits the matrix for one reading. Patches the screen cannot show, and patches blown out in the photo, are left out;
    /// nil when fewer than `minReliablePatches` remain or no matrix exists.
    ///
    /// The fit is the engine's weighted ridge fit (the same one a calibration run uses). It would also bake the exposure
    /// of the reference shot into the matrix, so the overall gain is taken out afterwards: the neutral patches keep the
    /// luminance they were measured with. The correction fixes colour, not brightness, whatever the batch's own exposures.
    static func solve(_ measured: [SIMD3<Double>]) -> Solution? {
        let kept = zip(patches, measured).filter {
            $0.0.isReliable && $0.1.x.isFinite && $0.1.y.isFinite && $0.1.z.isFinite && $0.1.min() >= 0 && $0.1.max() <= clipLevel
        }
        guard kept.count >= minReliablePatches else { return nil }
        let codes = kept.map { SIMD3($0.0.p3[0], $0.0.p3[1], $0.0.p3[2]) }
        let seenCodes = kept.map(\.1)
        let linearSeen = seenCodes.map(CameraCalibrationAnalysis.linear)
        let linearTarget = codes.map(CameraCalibrationAnalysis.linear)
        guard let raw = CameraCalibrationAnalysis.fitLinearMatrix(measured: linearSeen, target: linearTarget,
                                                                  weights: Array(repeating: 1, count: kept.count)) else { return nil }
        func deltaE(_ target: SIMD3<Double>, _ shown: SIMD3<Double>) -> Double {
            CameraCalibrationAnalysis.deltaE2000(CameraCalibrationAnalysis.lab(p3: target), CameraCalibrationAnalysis.lab(p3: shown))
        }
        var before = 0.0, after = 0.0, worst = 0.0
        for (index, code) in codes.enumerated() {
            before += deltaE(code, seenCodes[index])
            let e = deltaE(code, CameraCalibrationAnalysis.gamma(raw * linearSeen[index]))
            after += e
            worst = max(worst, e)
        }
        // The grey ramp (white and the neutrals, not the black) says what the exposure did.
        let neutral = kept.indices.filter { kept[$0].0.name.hasPrefix("white") || kept[$0].0.name.hasPrefix("neutral") }
        guard !neutral.isEmpty else { return nil }
        let measuredY = neutral.reduce(0.0) { $0 + CameraCalibrationAnalysis.luminanceOf(linearSeen[$1]) }
        let correctedY = neutral.reduce(0.0) { $0 + CameraCalibrationAnalysis.luminanceOf(raw * linearSeen[$1]) }
        guard measuredY > 0, correctedY > 0, (measuredY / correctedY).isFinite else { return nil }
        let matrix = raw * (measuredY / correctedY)
        func luminance(_ code: SIMD3<Double>) -> Double { CameraCalibrationAnalysis.luminanceOf(CameraCalibrationAnalysis.linear(code)) }
        return Solution(matrix: matrix, before: before / Double(kept.count), after: after / Double(kept.count), maxAfter: worst,
                        used: kept.count, target: codes.map(luminance), seen: seenCodes.map(luminance))
    }

    /// The decision: every test below has to pass.
    private static func trusted(_ solution: Solution, deviceModel: String, cameraID: String, aspect: Double, createdAt: Date) throws -> Fit {
        let before = solution.before, after = solution.after
        let m = solution.matrix
        // Row-major, linear Display P3 (simd is column-major).
        let flat = [m[0][0], m[1][0], m[2][0], m[0][1], m[1][1], m[2][1], m[0][2], m[1][2], m[2][2]]
        let rowSums: [Double] = (0..<3).map { row in flat[row * 3] + flat[row * 3 + 1] + flat[row * 3 + 2] }
        guard after.isFinite, after <= maxAverageAfter, after <= before * requiredImprovement, solution.maxAfter <= maxPatchAfter,
              solution.used >= minReliablePatches, correlation(solution.target, solution.seen) >= minLuminanceCorrelation,
              flat.allSatisfy(\.isFinite), rowSums.allSatisfy({ rowSumRange.contains($0) }) else {
            throw Failure.notTrusted(before: before, after: after)
        }
        let reference = CameraColorReference(matrix: flat, chartID: chartID, focus: nil, deviceModel: deviceModel,
                                             cameraID: cameraID, createdAt: createdAt, appliedToPixels: false)
        return Fit(reference: reference, averageBefore: before, averageAfter: after, maxAfter: solution.maxAfter, aspect: aspect)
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


/// A creative look slate is separate from the neutral chart used to solve a colour matrix.
/// Only an allowlisted camera and a bundled city identifier are ever read from the QR.
struct OsmoSlate: Sendable {
    enum Camera: String, CaseIterable, Sendable {
        case pocket = "P3", action = "A6"
        var name: String { self == .pocket ? "Pocket 3" : "Action 6" }
        func accepts(_ filename: String) -> Bool {
            let lower = filename.lowercased()
            return lower == file.lowercased() || lower == downloadName.lowercased()
        }
        var downloadName: String {
            switch self {
            case .pocket: "DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube"
            case .action: "DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube"
            }
        }
        var file: String { self == .pocket ? "Pocket3-DLogM-709.cube" : "Action6-DLogM-709.cube" }
    }
    static let adaptiveCities: Set<String> = [
        "shotguide-summer_platform", "shotguide-otaru_snow", "shotguide-jeonju_table",
        "shotguide-golden_years_film", "shotguide-tokyo_street"
    ]
    let adaptive: Bool
    let camera: Camera
    let isLog: Bool
    let strength: Int
    let city: String

    init?(_ payload: String) {
        guard payload.utf8.count <= 100 else { return nil }
        let fields = payload.split(separator: ":", omittingEmptySubsequences: false)
        guard fields.count == 6, fields[0] == "BOKKI", fields[1] == "1" || fields[1] == "2",
              let source = Camera(rawValue: String(fields[2])), fields[3] == "M" || fields[3] == "N",
              let level = Int(fields[4]), (0...10).contains(level), String(level) == fields[4],
              fields[5].hasPrefix("shotguide-"), fields[5].count > 10,
              fields[5].dropFirst(10).utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }) else { return nil }
        adaptive = fields[1] == "2"
        // v2 is opt-in and uses only current IDs. Legacy aliases are confined to v1.
        if adaptive {
            guard fields[3] == "N", level > 0, Self.adaptiveCities.contains(String(fields[5])) else { return nil }
        }
        camera = source
        isLog = fields[3] == "M"
        strength = level
        city = CameraLUTPresets.currentIdentifier(String(fields[5]))
    }

    var payload: String {
        "BOKKI:\(adaptive ? 2 : 1):\(camera.rawValue):\(isLog ? "M" : "N"):\(strength):\(city)"
    }

    // The QR remains visible in an untrimmed export. Record only that it has already been handled.
    private static let marker = VideoEncoding.lookIdentifier
    static func markConsumed(_ items: [AVMetadataItem]) -> [AVMetadataItem] {
        let item = AVMutableMetadataItem()
        item.identifier = marker
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        item.value = "1" as NSString
        return items.filter { $0.identifier != marker } + [item]
    }

    // The only defined marker is consumed. Unknown, unreadable or conflicting markers are unsafe too.
    static func permitsScan(_ items: [AVMetadataItem]) -> Bool {
        !items.contains { $0.identifier == marker || $0.identifier == CaptureLook.key }
    }

    /// Only for a single movie requested from Chart. This never starts a second QR scan.
    static func unappliedNote(_ url: URL, detectedLog: Bool) async -> String {
        let items = try? await AVURLAsset(url: url).load(.metadata)
        return await unappliedNote(items, detectedLog: detectedLog)
    }

    static func unappliedNote(_ items: [AVMetadataItem]?, detectedLog: Bool) async -> String {
        let uncertain = "Couldn’t verify this video’s look history. No QR look was added. Try the original recording."
        guard let items else { return uncertain }
        let markers = items.filter { $0.identifier == marker }
        if !markers.isEmpty {
            guard markers.count == 1, !items.contains(where: { $0.identifier == CaptureLook.key }),
                  (try? await markers[0].load(.stringValue)) == "1" else { return uncertain }
            return "This QR was already processed. To change the look, open the original recording."
        }
        guard permitsScan(items) else { return uncertain }
        if detectedLog { return "Apple Log detected. The Chart QR was skipped to avoid a second conversion." }
        return "No single BOKKI QR was readable. Check that the full code and white border appear in the first 2 seconds, then reopen the original video."
    }

    static func read(_ url: URL, start: CMTime) async -> OsmoSlate? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata), permitsScan(items), !Task.isCancelled else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1200, height: 1200)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.12, preferredTimescale: 600)
        var fallback: CIDetector?
        for offset in [0.45, 1.35, 0.0] {
            guard !Task.isCancelled else { return nil }
            let time = CMTimeAdd(start, CMTime(seconds: offset, preferredTimescale: 600))
            guard let frame = try? await generator.image(at: time).image else { continue }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            do {
                try VNImageRequestHandler(cgImage: frame, options: [:]).perform([request])
            } catch {
                if Task.isCancelled { return nil }
            }
            var slates = request.results?.compactMap { $0.payloadStringValue.flatMap(OsmoSlate.init) } ?? []
            // Vision may not return a payload on a compressed frame. Reuse one decoder for this clip.
            if slates.isEmpty, !Task.isCancelled {
                if fallback == nil {
                    fallback = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
                }
                let codes = fallback?.features(in: CIImage(cgImage: frame)) as? [CIQRCodeFeature] ?? []
                slates = codes.compactMap { $0.messageString.flatMap(OsmoSlate.init) }
            }
            if slates.count > 1 { return nil }
            if let first = slates.first { return first }
        }
        return nil
    }
}
