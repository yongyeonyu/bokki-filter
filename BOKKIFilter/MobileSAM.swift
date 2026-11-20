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
    /// "No mask yet", the decoder's dense input: the same million numbers for every tap, so filled once.
    private var dense: MLMultiArray?

    private func noMaskInput(_ weights: PromptWeights) throws -> MLMultiArray {
        lock.lock(); defer { lock.unlock() }
        if let dense { return dense }
        let made = try MLMultiArray(shape: [1, 256, 64, 64], dataType: .float32)
        let dp = made.dataPointer.bindMemory(to: Float32.self, capacity: 256 * 4096)
        for c in 0..<256 { for i in 0..<4096 { dp[c * 4096 + i] = Float(weights.noMask[c]) } }
        dense = made
        return made
    }

    /// The array's numbers in order: straight from memory when they lie there plainly (Float32 or Float16, no gaps), else one
    /// by one.
    static func floats(_ array: MLMultiArray) -> [Float] {
        let n = array.count
        let shape = array.shape.map(\.intValue), strides = array.strides.map(\.intValue)
        var expected = 1, plain = shape.count == strides.count
        for i in stride(from: shape.count - 1, through: 0, by: -1) where plain {
            if shape[i] > 1, strides[i] != expected { plain = false }
            expected *= shape[i]
        }
        if plain {
            switch array.dataType {
            case .float32:
                return Array(UnsafeBufferPointer(start: array.dataPointer.bindMemory(to: Float32.self, capacity: n), count: n))
            case .float16:
                let p = array.dataPointer.bindMemory(to: Float16.self, capacity: n)
                return (0..<n).map { Float(p[$0]) }
            default: break
            }
        }
        return (0..<n).map { array[$0].floatValue }
    }

    struct PromptWeights {
        let gaussian: [[Double]]
        let positive: [Double]
        let noMask: [Double]
        /// A point that is not the thing, the two corners of a box, and the filler after points with no box.
        var negative: [Double] = []
        var corners: [[Double]] = []
        var notAPoint: [Double] = []
    }

    /// What the person showed the model, 0...1 across the picture, top left first: points on (`true`) or off the thing, and
    /// a box around it. At most 8 points.
    struct Prompt: Sendable {
        var points: [(CGPoint, Bool)] = []
        var box: CGRect?
    }

    static var isAvailable: Bool { modelURL("mobile_sam_encoder") != nil && modelURL("mobile_sam_decoder") != nil }

    private static func modelURL(_ name: String, bundle: Bundle = .main) -> URL? { bundle.url(forResource: name, withExtension: "mlmodelc") }

    private func models() throws -> (encoder: MLModel, decoder: MLModel, prompt: PromptWeights) {
        lock.lock(); defer { lock.unlock() }
        if let loaded { return loaded }
        guard let e = Self.modelURL("mobile_sam_encoder"), let d = Self.modelURL("mobile_sam_decoder"),
              let p = Bundle.main.url(forResource: "mobile_sam_prompt_encoder_weights", withExtension: "json"),
              let weights = Self.promptWeights(from: try Data(contentsOf: p)) else { throw Failure.modelMissing }
        // The CPU: the numbers the conversion was verified against (the simulator runs the same). On an iPhone 11 Pro (A13) the
        // GPU and Neural Engine gave an empty mask for every tap, took 4–9 s for the first picture and held about 790 MB; the CPU
        // picked the person in 0.8 s with about 150 MB (2026-11-20, `-BokkiBench sam`).
        let config = MLModelConfiguration()
        config.computeUnits = Self.computeUnits
        let made = (try MLModel(contentsOf: e, configuration: config), try MLModel(contentsOf: d, configuration: config), weights)
        loaded = made
        return made
    }

    /// Loads the models now (the first Pick otherwise pays for it).
    func prepare() throws { _ = try models() }

    static var computeUnits: MLComputeUnits {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let i = arguments.firstIndex(of: "-BokkiSAMUnits"), arguments.indices.contains(i + 1) {
            switch arguments[i + 1] {
            case "cpuOnly": return .cpuOnly
            case "cpuAndGPU": return .cpuAndGPU
            case "cpuAndNeuralEngine": return .cpuAndNeuralEngine
            default: break
            }
        }
        #endif
        return .cpuOnly
    }

    static func promptWeights(from data: Data) -> PromptWeights? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let gaussian = json["gaussian_matrix"] as? [[Double]], gaussian.count == 2, gaussian.allSatisfy({ $0.count == 128 }),
              let points = json["point_embeddings"] as? [[Double]], points.count >= 2, points[1].count == 256,
              let noMask = json["no_mask_embed"] as? [Double], noMask.count == 256 else { return nil }
        var weights = PromptWeights(gaussian: gaussian, positive: points[1], noMask: noMask)
        if points.count >= 4, points.allSatisfy({ $0.count == 256 }), let filler = json["not_a_point_embed"] as? [Double], filler.count == 256 {
            weights.negative = points[0]
            weights.corners = [points[2], points[3]]
            weights.notAPoint = filler
        }
        return weights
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
        MaskEdges.context.render(small, toBitmap: &rgba, rowBytes: width * 4,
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
        token(x: x, y: y, kind: weights.positive, weights: weights, offset: 0.5)
    }

    /// One position as sines and cosines plus what kind of position it is. Points sit in the middle of their pixel, box corners
    /// on it (as in SAM).
    private static func token(x: Double, y: Double, kind: [Double], weights: PromptWeights, offset: Double) -> [Double] {
        let nx = (x + offset) / Double(side) * 2 - 1, ny = (y + offset) / Double(side) * 2 - 1
        var token = [Double](repeating: 0, count: 256)
        for j in 0..<128 {
            let angle = 2 * Double.pi * (nx * weights.gaussian[0][j] + ny * weights.gaussian[1][j])
            token[j] = sin(angle)
            token[128 + j] = cos(angle)
        }
        for j in 0..<min(256, kind.count) { token[j] += kind[j] }
        return token
    }

    /// The whole prompt as the decoder's tokens. `width`, `height`: the picture in the 1024 square. Without a box SAM adds a
    /// filler token after the points; a box is its two corners. Empty when the weights cannot say it (no negative or box kinds).
    static func tokens(for prompt: Prompt, width: Int, height: Int, weights: PromptWeights) -> [[Double]] {
        let w = Double(width), h = Double(height)
        func at(_ p: CGPoint) -> (Double, Double) { (Double(min(1, max(0, p.x))) * w, Double(min(1, max(0, p.y))) * h) }
        var tokens: [[Double]] = []
        for (point, on) in prompt.points.prefix(8) {
            if !on && weights.negative.isEmpty { continue }
            let (x, y) = at(point)
            tokens.append(token(x: x, y: y, kind: on ? weights.positive : weights.negative, weights: weights, offset: 0.5))
        }
        if let box = prompt.box?.standardized, weights.corners.count == 2 {
            let (x0, y0) = at(box.origin), (x1, y1) = at(CGPoint(x: box.maxX, y: box.maxY))
            tokens.append(token(x: x0, y: y0, kind: weights.corners[0], weights: weights, offset: 0.5))
            tokens.append(token(x: x1, y: y1, kind: weights.corners[1], weights: weights, offset: 0.5))
        } else if !tokens.isEmpty, !weights.notAPoint.isEmpty {
            tokens.append(weights.notAPoint)
        }
        return tokens
    }

    /// Picks which of the model's three outlines to use: the biggest of those it trusts, else the one it trusts most. The three
    /// are a part, a thing and the whole it belongs to; the person tapping a coat usually means the person.
    /// `sensitivity` (0...1, the Pick slider) says how much a tap takes: 1 is the above; the middle takes the middle-sized outline
    /// (the thing, not the whole it belongs to); 0 the smallest (a part: the coat, not the person).
    static func choose(scores: [Double], coverage: [Double], sensitivity: Double = 1) -> Int {
        if sensitivity < 0.75, scores.count >= 2, scores.count == coverage.count {
            let bySize = scores.indices.sorted { coverage[$0] < coverage[$1] }
            return sensitivity < 0.25 ? bySize[0] : bySize[bySize.count / 2]
        }
        let trusted = scores.indices.filter { scores[$0] >= Self.trusted }
        if let best = trusted.max(by: { coverage[$0] < coverage[$1] }) { return best }
        return scores.indices.max(by: { scores[$0] < scores[$1] }) ?? 0
    }

    /// The outline of what is at `point` (0...1 across the picture, top left first) as a grey mask of the picture's own shape,
    /// white where the thing is.
    func mask(at point: CGPoint, in embedding: Embedding, sensitivity: Double = 1) throws -> CGImage {
        try mask(for: Prompt(points: [(point, true)]), in: embedding, sensitivity: sensitivity)
    }

    /// The outline the prompt asks for. With a box the model's most trusted outline is taken (the box already says how big
    /// the thing is); with points only, the biggest trusted one.
    func mask(for prompt: Prompt, in embedding: Embedding, sensitivity: Double = 1) throws -> CGImage {
        let (_, decoder, weights) = try models()
        var tokens = Self.tokens(for: prompt, width: embedding.width, height: embedding.height, weights: weights)
        if tokens.isEmpty, let first = prompt.points.first(where: { $0.1 })?.0 {
            tokens = [Self.pointToken(x: Double(first.x) * Double(embedding.width), y: Double(first.y) * Double(embedding.height), weights: weights)]
        }
        guard !tokens.isEmpty, tokens.count <= 10 else { throw Failure.badImage }
        let sparse = try MLMultiArray(shape: [1, NSNumber(value: tokens.count), 256], dataType: .float32)
        let sp = sparse.dataPointer.bindMemory(to: Float32.self, capacity: tokens.count * 256)
        for (i, token) in tokens.enumerated() { for j in 0..<256 { sp[i * 256 + j] = Float32(token[j]) } }
        let dense = try noMaskInput(weights)
        let out = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "image_embeddings": MLFeatureValue(multiArray: embedding.values), "sparse_embeddings": MLFeatureValue(multiArray: sparse),
            "dense_embeddings": MLFeatureValue(multiArray: dense)]))
        guard let masks = out.featureValue(for: "masks")?.multiArrayValue, let quality = out.featureValue(for: "iou_predictions")?.multiArrayValue,
              masks.count >= 3 * 65536, quality.count >= 3 else { throw Failure.badOutput }
        // The masks are 256 across, a quarter of the 1024 square; the picture sits at its top left.
        let mw = max(1, Int((Double(embedding.width) / 4).rounded())), mh = max(1, Int((Double(embedding.height) / 4).rounded()))
        // Read once from memory: going through the array one boxed number at a time cost about 200 000 calls per tap.
        let values = Self.floats(masks)
        var coverage = [Double](repeating: 0, count: 3)
        for m in 0..<3 {
            var on = 0
            for yy in 0..<mh { for xx in 0..<mw where values[m * 65536 + yy * 256 + xx] > 0 { on += 1 } }
            coverage[m] = Double(on) / Double(mw * mh)
        }
        let scores = (0..<3).map { quality[$0].doubleValue }
        let chosen = prompt.box == nil ? Self.choose(scores: scores, coverage: coverage, sensitivity: sensitivity) : (scores.indices.max { scores[$0] < scores[$1] } ?? 0)
        var bytes = [UInt8](repeating: 0, count: mw * mh)
        for yy in 0..<mh {
            for xx in 0..<mw {
                // A soft edge from the model's own number, so the outline is not stair-stepped.
                let logit = Double(values[chosen * 65536 + yy * 256 + xx])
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
