import CoreImage
import CoreVideo
import Foundation

/// A camera's log footage turned into normal colour, ahead of the look. No camera maker's file or data goes in here.
struct DLogConversion: Sendable {
    /// Each channel's value through the curve, sampled evenly from 0 to 1 in the frame's own stored values.
    let curves: [[Float]]
    /// Then a 3 x 3 matrix on linear light, row by row.
    let matrix: [Float]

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

    init(curves: [[Float]], matrix: [Float]) {
        self.curves = curves
        self.matrix = matrix
    }

    /// Rec.709 as video frames carry it. This is not `CGColorSpace.itur_709`, whose tone differs enough to show.
    static let videoRec709: CGColorSpace? = CVImageBufferCreateColorSpaceFromAttachments([
        kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
        kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
        kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
    ] as CFDictionary)?.takeRetainedValue()

    /// The same step in a preview and in a saved file, so the two match.
    func apply(to image: CIImage) -> CIImage {
        guard let space = Self.videoRec709, curves.count == 3, matrix.count == 9 else { return image }
        let count = curves[0].count
        var table: [Float] = []
        table.reserveCapacity(count * 3)
        for index in 0..<count { for channel in 0..<3 { table.append(curves[channel][index]) } }
        let straight = image.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": table.withUnsafeBytes { Data($0) },
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputColorSpace": space,
        ])
        return straight.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(matrix[0]), y: CGFloat(matrix[1]), z: CGFloat(matrix[2]), w: 0),
            "inputGVector": CIVector(x: CGFloat(matrix[3]), y: CGFloat(matrix[4]), z: CGFloat(matrix[5]), w: 0),
            "inputBVector": CIVector(x: CGFloat(matrix[6]), y: CGFloat(matrix[7]), z: CGFloat(matrix[8]), w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
    }

    #if DEBUG
    /// Changes nothing, to test that the step itself keeps 10-bit frames intact.
    static let identity = DLogConversion(curves: Array(repeating: (0..<33).map { Float($0) / 32 }, count: 3), matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1])
    #endif
}
