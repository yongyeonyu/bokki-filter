import CoreImage
import CoreML
import Foundation
import ImageIO

/// MobileSAM, the "tap a thing and get its outline" model (Apache 2.0; see Models/MobileSAM/NOTICE.md). The picture goes through
/// the encoder once (`embed`), and every tap after that only runs the small decoder (`mask`). Everything stays on the device.
final class MobileSAM: @unchecked Sendable {
    static let shared = MobileSAM()

    /// What the encoder made of one picture: the model's view of it, and how the picture sat in the model's 1024 square.
    struct Embedding: @unchecked Sendable {
        fileprivate let values: MLMultiArray
        /// The picture's size in the 1024 square (long edge 1024, top left).
        let width: Int
        let height: Int
    }

    enum Failure: Error { case modelMissing, badImage, badOutput }

    static let side = 1024
    private static let mean: [Float] = [123.675, 116.28, 103.53]
    private static let deviation: [Float] = [58.395, 57.12, 57.375]
    /// A mask must be this sure of itself (the model's own quality guess) to be chosen over a smaller one.
    static let trusted = 0.9

    private let lock = NSLock()
    private var loaded: (encoder: MLModel, decoder: MLModel, prompt: PromptWeights)?

    struct PromptWeights {
        let gaussian: [[Double]]
        let positive: [Double]
        let noMask: [Double]
    }

    static var isAvailable: Bool { modelURL("mobile_sam_encoder") != nil && modelURL("mobile_sam_decoder") != nil }

    private static func modelURL(_ name: String, bundle: Bundle = .main) -> URL? { bundle.url(forResource: name, withExtension: "mlmodelc") }

    private func models() throws -> (encoder: MLModel, decoder: MLModel, prompt: PromptWeights) {
        lock.lock(); defer { lock.unlock() }
        if let loaded { return loaded }
        guard let e = Self.modelURL("mobile_sam_encoder"), let d = Self.modelURL("mobile_sam_decoder"),
              let p = Bundle.main.url(forResource: "mobile_sam_prompt_encoder_weights", withExtension: "json"),
              let weights = Self.promptWeights(from: try Data(contentsOf: p)) else { throw Failure.modelMissing }
        // The setting the conversion was verified against: other units can change the numbers or crash.
        let config = MLModelConfiguration()
        config.computeUnits = .all
        let made = (try MLModel(contentsOf: e, configuration: config), try MLModel(contentsOf: d, configuration: config), weights)
        loaded = made
        return made
    }

    static func promptWeights(from data: Data) -> PromptWeights? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gaussian = json["gaussian_matrix"] as? [[Double]], gaussian.count == 2, gaussian.allSatisfy({ $0.count == 128 }),
              let points = json["point_embeddings"] as? [[Double]], points.count >= 2, points[1].count == 256,
              let noMask = json["no_mask_embed"] as? [Double], noMask.count == 256 else { return nil }
        return PromptWeights(gaussian: gaussian, positive: points[1], noMask: noMask)
    }

    // MARK: Encoder

    /// The picture as the encoder wants it: long edge 1024 at the top left, normalised, the rest zero. Slow on a phone (a second
    /// or so): off the main actor.
    func embed(_ image: CIImage) throws -> Embedding {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0, !extent.isInfinite else { throw Failure.badImage }
        let scale = CGFloat(Self.side) / max(extent.width, extent.height)
        let width = max(1, Int((extent.width * scale).rounded())), height = max(1, Int((extent.height * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let small = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(width) / extent.width, y: CGFloat(height) / extent.height))
        CIContext(options: [.cacheIntermediates: false]).render(small, toBitmap: &rgba, rowBytes: width * 4,
                                                                bounds: CGRect(x: 0, y: 0, width: width, height: height),
                                                                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let input = try MLMultiArray(shape: [1, 3, NSNumber(value: Self.side), NSNumber(value: Self.side)], dataType: .float32)
        let p = input.dataPointer.bindMemory(to: Float32.self, capacity: 3 * Self.side * Self.side)
        let plane = Self.side * Self.side
        // `render(toBitmap:)` writes the top row first, which is the order the model wants.
        for c in 0..<3 {
            for y in 0..<Self.side {
                for x in 0..<Self.side {
                    p[c * plane + y * Self.side + x] = (x < width && y < height)
                        ? (Float(rgba[(y * width + x) * 4 + c]) - Self.mean[c]) / Self.deviation[c] : 0
                }
            }
        }
        let out = try models().encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(multiArray: input)]))
        guard let values = out.featureValue(for: "image_embeddings")?.multiArrayValue else { throw Failure.badOutput }
        return Embedding(values: values, width: width, height: height)
    }

    // MARK: Decoder

    /// The prompt for one tap: the point's position as sines and cosines, plus the "foreground point" embedding. `x`, `y`: pixels
    /// in the 1024 square.
    static func pointToken(x: Double, y: Double, weights: PromptWeights) -> [Double] {
        let nx = (x + 0.5) / Double(side) * 2 - 1, ny = (y + 0.5) / Double(side) * 2 - 1
        var token = [Double](repeating: 0, count: 256)
        for j in 0..<128 {
            let angle = 2 * Double.pi * (nx * weights.gaussian[0][j] + ny * weights.gaussian[1][j])
            token[j] = sin(angle)
            token[128 + j] = cos(angle)
        }
        for j in 0..<256 { token[j] += weights.positive[j] }
        return token
    }

    /// Picks which of the model's three outlines to use: the biggest of those it trusts, else the one it trusts most. The three
    /// are a part, a thing and the whole it belongs to; the person tapping a coat usually means the person.
    static func choose(scores: [Double], coverage: [Double]) -> Int {
        let trusted = scores.indices.filter { scores[$0] >= Self.trusted }
        if let best = trusted.max(by: { coverage[$0] < coverage[$1] }) { return best }
        return scores.indices.max(by: { scores[$0] < scores[$1] }) ?? 0
    }

    /// The outline of what is at `point` (0...1 across the picture, top left first) as a grey mask of the picture's own shape,
    /// white where the thing is.
    func mask(at point: CGPoint, in embedding: Embedding) throws -> CGImage {
        let (_, decoder, weights) = try models()
        let x = Double(min(1, max(0, point.x))) * Double(embedding.width), y = Double(min(1, max(0, point.y))) * Double(embedding.height)
        let token = Self.pointToken(x: x, y: y, weights: weights)
        let sparse = try MLMultiArray(shape: [1, 1, 256], dataType: .float32)
        for j in 0..<256 { sparse[j] = NSNumber(value: token[j]) }
        let dense = try MLMultiArray(shape: [1, 256, 64, 64], dataType: .float32)
        let dp = dense.dataPointer.bindMemory(to: Float32.self, capacity: 256 * 4096)
        for c in 0..<256 { for i in 0..<4096 { dp[c * 4096 + i] = Float(weights.noMask[c]) } }
        let out = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "image_embeddings": MLFeatureValue(multiArray: embedding.values), "sparse_embeddings": MLFeatureValue(multiArray: sparse),
            "dense_embeddings": MLFeatureValue(multiArray: dense)]))
        guard let masks = out.featureValue(for: "masks")?.multiArrayValue, let quality = out.featureValue(for: "iou_predictions")?.multiArrayValue,
              masks.count >= 3 * 65536, quality.count >= 3 else { throw Failure.badOutput }
        // The masks are 256 across, a quarter of the 1024 square; the picture sits at its top left.
        let mw = max(1, Int((Double(embedding.width) / 4).rounded())), mh = max(1, Int((Double(embedding.height) / 4).rounded()))
        var coverage = [Double](repeating: 0, count: 3)
        for m in 0..<3 {
            var on = 0
            for yy in 0..<mh { for xx in 0..<mw where masks[m * 65536 + yy * 256 + xx].floatValue > 0 { on += 1 } }
            coverage[m] = Double(on) / Double(mw * mh)
        }
        let chosen = Self.choose(scores: (0..<3).map { quality[$0].doubleValue }, coverage: coverage)
        var bytes = [UInt8](repeating: 0, count: mw * mh)
        for yy in 0..<mh {
            for xx in 0..<mw {
                // A soft edge from the model's own number, so the outline is not stair-stepped.
                let logit = Double(masks[chosen * 65536 + yy * 256 + xx].floatValue)
                bytes[yy * mw + xx] = UInt8(max(0, min(255, 255 / (1 + exp(-logit * 1.5)))))
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: mw, height: mh, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: mw,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw Failure.badOutput }
        return image
    }
}
