import CoreImage
import CoreVideo
import CameraLUTCore
import Foundation

/// A camera's log footage turned into normal colour, ahead of the look. No camera maker's file or data goes in here.
struct DLogConversion: Sendable {
    private var inputTable: (dimension: Int, rgba: Data)?

    init(inputCube: CubeLUT) {
        self.init(curves: [], matrix: [])
        var rgba = [Float]()
        rgba.reserveCapacity(inputCube.values.count * 4)
        for rgb in inputCube.values {
            rgba.append(rgb.red)
            rgba.append(rgb.green)
            rgba.append(rgb.blue)
            rgba.append(1)
        }
        inputTable = (inputCube.descriptor.size, rgba.withUnsafeBytes { Data($0) })
    }

    /// Each channel's value through the curve, sampled evenly from 0 to 1 in the frame's own stored values.
    let curves: [[Float]]
    /// Then a 3 x 3 matrix on linear light, row by row.
    let matrix: [Float]
    /// Optionally a second per-channel curve after the matrix, in the frame's Rec.709 video values (the matrix's linear result
    /// encoded with the Rec.709 curve). nil for D-Log, which has none.
    let outputCurves: [[Float]]?

    /// Osmo Action 6, switched on by hand. TEMPORARY: tuned by eye on the owner's own footage, not measured, and not an exact
    /// conversion. When pairs of the same scene in log and normal mode exist, measure them (`tools/dlog_fit.py`,
    /// `docs/dlog-action6.md`) and replace these values here.
    static let action6: DLogConversion? = DLogConversion(black: 0.06, white: 1, midGrey: 0.44, contrast: 1.3, saturation: 1.25)

    /// A rising S-curve between a black and a white point that lands `midGrey` on Rec.709's mid grey, then saturation.
    init(black: Float, white: Float, midGrey: Float, contrast: Float, saturation: Float) {
        let knee = pow(midGrey / (1 - midGrey), contrast) * (1 - 0.409) / 0.409
        let curve = (0..<65).map { index -> Float in
            let value = min(max((Float(index) / 64 - black) / (white - black), 0.00001), 0.99999)
            let rising = pow(value, contrast)
            return rising / (rising + knee * pow(1 - value, contrast))
        }
        let (r, g, b): (Float, Float, Float) = (0.2126, 0.7152, 0.0722)
        let rest = 1 - saturation
        self.init(curves: [curve, curve, curve], matrix: [
            rest * r + saturation, rest * g, rest * b,
            rest * r, rest * g + saturation, rest * b,
            rest * r, rest * g, rest * b + saturation,
        ])
    }

    init(curves: [[Float]], matrix: [Float], outputCurves: [[Float]]? = nil) {
        self.curves = curves
        self.matrix = matrix
        self.outputCurves = outputCurves
    }

    /// Apple Log footage (recognised by its file tag, see `LogDetection`) turned into a normal Rec.709 picture: the published
    /// Apple Log decode to scene-linear light, BT.2020 to BT.709 primaries, then OUR display rendering with a soft highlight
    /// shoulder. The rendering is tuned by eye and is not Apple's LUT or any official transform. Output is SDR.
    static let appleLog: DLogConversion? = {
        let size = 513
        // Scene light is scaled by 1/sceneScale on the way through, so Apple Log's highlights (up to about 12 times white
        // reflectance at full signal) fit the 0...1 range of a curve; the second curve scales them back.
        let scale = AppleLogCurve.sceneScale
        let decode = (0..<size).map { Float(AppleLogCurve.rec709Encode(min(max(AppleLogCurve.decode(Double($0) / Double(size - 1)) / scale, 0), 1))) }
        let render = (0..<size).map { Float(AppleLogCurve.rec709Encode(AppleLogCurve.render(AppleLogCurve.rec709Decode(Double($0) / Double(size - 1)) * scale))) }
        return DLogConversion(
            curves: [decode, decode, decode],
            matrix: AppleLogCurve.rec2020ToRec709,
            outputCurves: [render, render, render])
    }()

    /// Rec.709 as video frames carry it. This is not `CGColorSpace.itur_709`, whose tone differs enough to show.
    static let videoRec709: CGColorSpace? = CVImageBufferCreateColorSpaceFromAttachments([
        kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
        kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
        kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
    ] as CFDictionary)?.takeRetainedValue()

    /// The colour space video frames with these tags are in; nil for tags Core Video does not know.
    static func space(primaries: String, transfer: String, matrix: String) -> CGColorSpace? {
        CVImageBufferCreateColorSpaceFromAttachments([
            kCVImageBufferColorPrimariesKey: primaries as CFString,
            kCVImageBufferTransferFunctionKey: transfer as CFString,
            kCVImageBufferYCbCrMatrixKey: matrix as CFString,
        ] as CFDictionary)?.takeRetainedValue()
    }

    /// A frame that arrived in `space`, with its stored values read as Rec.709 instead: what the saved file's conversion starts
    /// from (it reads the source's buffers as Rec.709). The same space in and out changes nothing.
    static func storedValues(of image: CIImage, in space: CGColorSpace) -> CIImage {
        guard let rec709 = videoRec709 else { return image }
        return image.matchedFromWorkingSpace(to: space)?.matchedToWorkingSpace(from: rec709) ?? image
    }

    /// The same step in a preview and in a saved file, so the two match.
    func apply(to image: CIImage) -> CIImage {
        guard let space = Self.videoRec709 else { return image }
        if let inputTable {
            // Match the encoded samples used by the preview and the export. The table outputs Rec.709 codes.
            guard let encoded = image.matchedFromWorkingSpace(to: space) else { return image }
            let output = encoded.applyingFilter("CIColorCube", parameters: [
                "inputCubeDimension": inputTable.dimension, "inputCubeData": inputTable.rgba
            ])
            return output.matchedToWorkingSpace(from: space) ?? image
        }
        guard curves.count == 3, matrix.count == 9 else { return image }
        let straight = Self.curve(curves, in: image, space: space)
        let mixed = straight.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(matrix[0]), y: CGFloat(matrix[1]), z: CGFloat(matrix[2]), w: 0),
            "inputGVector": CIVector(x: CGFloat(matrix[3]), y: CGFloat(matrix[4]), z: CGFloat(matrix[5]), w: 0),
            "inputBVector": CIVector(x: CGFloat(matrix[6]), y: CGFloat(matrix[7]), z: CGFloat(matrix[8]), w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
        guard let outputCurves, outputCurves.count == 3 else { return mixed }
        return Self.curve(outputCurves, in: mixed, space: space)
    }

    private static func curve(_ curves: [[Float]], in image: CIImage, space: CGColorSpace) -> CIImage {
        let count = curves[0].count
        var table: [Float] = []
        table.reserveCapacity(count * 3)
        for index in 0..<count { for channel in 0..<3 { table.append(curves[channel][index]) } }
        return image.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": table.withUnsafeBytes { Data($0) },
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputColorSpace": space,
        ])
    }

    #if DEBUG
    /// Changes nothing, to test that the step itself keeps 10-bit frames intact.
    static let identity = DLogConversion(curves: Array(repeating: (0..<33).map { Float($0) / 32 }, count: 3), matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1])
    #endif
}

/// The numbers behind `DLogConversion.appleLog`. Apple Log is Apple's published transfer characteristic (Apple Log Profile White
/// Paper); the display rendering at the end is ours.
enum AppleLogCurve {
    static let r0 = -0.05641088
    static let rt = 0.01
    static let c = 47.28711236
    static let beta = 0.00964052
    static let gamma = 0.08550479
    static let delta = 0.69336945
    /// The signal where the square-root part meets the log part.
    static let pt = c * (rt - r0) * (rt - r0)
    /// Scene light is divided by this inside the two curves so that it stays within 0...1.
    static let sceneScale = 16.0

    /// Encoded signal 0...1 to scene-linear reflectance (0.18 is mid grey).
    static func decode(_ p: Double) -> Double {
        if p >= pt { return pow(2, (p - delta) / gamma) - beta }
        if p >= 0 { return (p / c).squareRoot() + r0 }
        return r0
    }

    /// Scene-linear reflectance to the encoded signal: the inverse of `decode` above R_0.
    static func encode(_ r: Double) -> Double {
        if r >= rt { return gamma * log2(r + beta) + delta }
        if r >= r0 { return c * (r - r0) * (r - r0) }
        return 0
    }

    /// BT.709 opto-electronic curve, as video frames carry it.
    static func rec709Encode(_ l: Double) -> Double {
        let v = min(max(l, 0), 1)
        return v < 0.018 ? 4.5 * v : 1.099 * pow(v, 0.45) - 0.099
    }

    static func rec709Decode(_ e: Double) -> Double {
        let v = min(max(e, 0), 1)
        return v < 0.081 ? v / 4.5 : pow((v + 0.099) / 1.099, 1 / 0.45)
    }

    /// Our display rendering of scene-linear light (Rec.709 primaries): unchanged up to 0.45, then a soft shoulder that
    /// approaches 1 and never reaches it, so highlights compress instead of clipping. Tuned by eye; mid grey 0.18 stays put.
    static func render(_ l: Double) -> Double {
        let knee = 0.45
        if l <= knee { return max(l, 0) }
        return knee + (1 - knee) * (1 - exp(-(l - knee) / (1 - knee)))
    }

    /// BT.2020 to BT.709 on linear light, row by row.
    static let rec2020ToRec709: [Float] = [
        1.6605, -0.5876, -0.0728,
        -0.1246, 1.1329, -0.0083,
        -0.0182, -0.1006, 1.1187,
    ]
}
