import CameraLUTRender
import Foundation

/// The colour editor's side of a recipe: what every field may be, the six colour ranges the chart edits, the three handles of
/// the curve, and the automatic first guess. Everything here is a plain function of numbers, so each part is tested directly.
enum CustomRecipe {
    // MARK: Ranges

    /// A stored or edited recipe is brought inside what the editor can make. Anything that is not a number is back to untouched,
    /// the step and fold terms are dropped (they run only on high-performance phones), and at most six colour ranges stay.
    static func sanitized(_ recipe: CameraLUTRecipe) -> CameraLUTRecipe {
        func fit(_ value: Double, _ range: ClosedRange<Double>, _ neutral: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : neutral
        }
        var clean = CameraLUTRecipe()
        clean.baseChroma = fit(recipe.baseChroma, 0...2.5, 1)
        clean.tint = fit(recipe.tint, -0.08...0.08, 0)
        clean.warmth = fit(recipe.warmth, -0.08...0.08, 0)
        clean.shadowWarmth = fit(recipe.shadowWarmth, -0.08...0.08, 0)
        clean.highlightWarmth = fit(recipe.highlightWarmth, -0.08...0.08, 0)
        clean.contrast = fit(recipe.contrast, -0.5...0.5, 0)
        clean.shadows = fit(recipe.shadows, -0.2...0.2, 0)
        clean.highlights = fit(recipe.highlights, -0.2...0.2, 0)
        clean.shadowTint = fit(recipe.shadowTint, -0.08...0.08, 0)
        clean.highlightTint = fit(recipe.highlightTint, -0.08...0.08, 0)
        clean.lightnessTwist = fit(recipe.lightnessTwist, -120...120, 0)
        clean.chromaTwist = fit(recipe.chromaTwist, -300...300, 0)
        clean.attractors = fit(recipe.attractors, 0...12, 0).rounded()
        clean.attractorHue = fit(recipe.attractorHue, 0...360, 0)
        clean.attractorStrength = fit(recipe.attractorStrength, 0...1, 0)
        clean.chromaDensity = fit(recipe.chromaDensity, 0...1.5, 0)
        clean.lightnessFlip = fit(recipe.lightnessFlip, 0...1, 0)
        clean.skinProtection = fit(recipe.skinProtection, 0...1, 0)
        clean.exposure = fit(recipe.exposure, -1.5...1.5, 0)
        // Steps and folds (high-performance phones draw them; others show the look without them).
        clean.hueSteps = fit(recipe.hueSteps, 0...24, 0).rounded()
        clean.hueStepOffset = fit(recipe.hueStepOffset, 0...360, 0)
        clean.hueStepMask = min(max(recipe.hueStepMask, 0), 0xFF_FFFF)
        clean.droppedChroma = fit(recipe.droppedChroma, 0...1, 1)
        clean.stepSharpness = fit(recipe.stepSharpness, 0...1, 0.7)
        clean.toneSteps = fit(recipe.toneSteps, 0...8, 0).rounded()
        clean.toneBias = fit(recipe.toneBias, -1...1, 0)
        clean.toneStepStrength = fit(recipe.toneStepStrength, 0...1, 0)
        clean.toneTowardMiddle = recipe.toneTowardMiddle
        clean.foldHue = fit(recipe.foldHue, 0...360, 0)
        clean.foldWidth = fit(recipe.foldWidth, 0...180, 0)
        clean.foldOverlaps = recipe.foldOverlaps
        clean.replacesCube = recipe.replacesCube
        // The hand-drawn curve: the engine's seven points, each within ±curveLimit (Shared/recipe-ranges.json "toneCurve").
        let curve = recipe.curveValues.map { fit($0, -curveLimit...curveLimit, 0) }
        clean.toneCurve = curve.allSatisfy { $0 == 0 } ? [] : curve
        clean.bands = recipe.bands.prefix(CameraLUTRecipe.maximumBands).map { band in
            var b = band
            b.hue = fit(band.hue, 0...360, 0)
            b.full = fit(band.full, 5...60, 25)
            b.fade = max(b.full, fit(band.fade, 5...120, 55))
            b.chromaLow = fit(band.chromaLow, 0...0.4, 0.02)
            b.chromaHigh = max(b.chromaLow, fit(band.chromaHigh, 0...0.4, 0.05))
            b.lightnessLow = fit(band.lightnessLow, -1...2, -1)
            b.lightnessHigh = max(b.lightnessLow, fit(band.lightnessHigh, -1...2, 2))
            b.hueShift = fit(band.hueShift, -90...90, 0)
            b.chroma = fit(band.chroma, 0...3, 1)
            b.lightness = fit(band.lightness, -0.3...0.3, 0)
            b.chromaCeiling = fit(band.chromaCeiling, 0.05...10, 10)
            return b
        }
        return clean
    }

    // MARK: Colour chart

    /// The six ranges of the chart under the graphs, by their centre in OKLCh degrees.
    struct Range: Equatable, Sendable {
        let name: String
        let hue: Double
    }

    static let ranges = [Range(name: "Red", hue: 29), Range(name: "Yellow", hue: 110), Range(name: "Green", hue: 142),
                         Range(name: "Cyan", hue: 195), Range(name: "Blue", hue: 264), Range(name: "Magenta", hue: 328)]

    /// What one range does now: the band that sits on it, or no change.
    struct Change: Equatable, Sendable {
        var hueShift = 0.0
        var chroma = 1.0
        var lightness = 0.0
        var isNeutral: Bool { hueShift == 0 && chroma == 1 && lightness == 0 }
    }

    static func change(in recipe: CameraLUTRecipe, range index: Int) -> Change {
        guard ranges.indices.contains(index),
              let band = recipe.bands.first(where: { abs($0.hue - ranges[index].hue) < 0.5 }) else { return Change() }
        return Change(hueShift: band.hueShift, chroma: band.chroma, lightness: band.lightness)
    }

    /// Writes what a range does. A neutral range leaves no band behind, so the recipe stays as short as it can.
    static func setChange(_ change: Change, range index: Int, in recipe: inout CameraLUTRecipe) {
        guard ranges.indices.contains(index) else { return }
        let hue = ranges[index].hue
        recipe.bands.removeAll { abs($0.hue - hue) < 0.5 }
        if !change.isNeutral {
            recipe.bands.append(CameraLUTRecipe.Band(hue: hue, full: 26, fade: 58, hueShift: change.hueShift, chroma: change.chroma,
                                                     lightness: change.lightness))
        }
        recipe.bands.sort { $0.hue < $1.hue }
    }

    // MARK: Curve

    /// The curve's three handles: the dark end, the contrast and the light end.
    /// How far one point of the hand-drawn curve may move lightness, up or down.
    static let curveLimit = 0.3
    /// How much of the curve's range a drag across the whole graph's height moves a point.
    static let curveReach = 0.6

    /// Where the curve's points sit along the grey ramp (0 dark … 1 light): 1/8 … 7/8.
    static var curvePositions: [Double] { (1...CameraLUTRecipe.curvePoints).map { Double($0) / 8 } }

    static func curveValue(at index: Int, in recipe: CameraLUTRecipe) -> Double {
        let values = recipe.curveValues
        return values.indices.contains(index) ? values[index] : 0
    }

    /// A drag of point `index` by `delta` (fraction of the graph's height, up is positive) from where it was taken.
    static func draggedCurve(_ index: Int, from start: Double, delta: Double, in recipe: inout CameraLUTRecipe) {
        guard (0..<CameraLUTRecipe.curvePoints).contains(index) else { return }
        var values = recipe.curveValues
        values[index] = min(max(start + delta * curveReach, -curveLimit), curveLimit)
        recipe.toneCurve = values.allSatisfy { $0 == 0 } ? [] : values
    }

    enum Handle: CaseIterable, Sendable {
        case shadows, contrast, highlights

        /// Where along the grey ramp the handle sits (0 dark … 1 light).
        var position: Double {
            switch self {
            case .shadows: 0.15
            case .contrast: 0.5
            case .highlights: 0.85
            }
        }

        var range: ClosedRange<Double> {
            switch self {
            case .shadows, .highlights: -0.2...0.2
            case .contrast: -0.5...0.5
            }
        }

        /// How much of the value a drag across the whole graph's height moves.
        var reach: Double {
            switch self {
            case .shadows, .highlights: 0.4
            case .contrast: 1.0
            }
        }
    }

    static func value(of handle: Handle, in recipe: CameraLUTRecipe) -> Double {
        switch handle {
        case .shadows: recipe.shadows
        case .contrast: recipe.contrast
        case .highlights: recipe.highlights
        }
    }

    /// A drag of `delta` (fraction of the graph's height, up is positive) from the value the handle had when it was taken.
    static func dragged(_ handle: Handle, from start: Double, delta: Double, in recipe: inout CameraLUTRecipe) {
        let value = min(max(start + delta * handle.reach, handle.range.lowerBound), handle.range.upperBound)
        switch handle {
        case .shadows: recipe.shadows = value
        case .contrast: recipe.contrast = value
        case .highlights: recipe.highlights = value
        }
    }

    // MARK: Automatic

    /// What the picture is like, from its pixels (sRGB bytes, RGBA).
    struct Measure: Equatable, Sendable {
        var dark: Double      // 5th percentile of brightness, 0...1
        var middle: Double    // median
        var light: Double     // 95th percentile
        var mean: SIMD3<Double>
        var colour: Double    // average spread between the strongest and weakest channel
    }

    static func measure(rgba bytes: [UInt8]) -> Measure? {
        let count = bytes.count / 4
        guard count >= 16 else { return nil }
        var levels = [UInt8](repeating: 0, count: count)
        var sum = SIMD3<Double>(repeating: 0)
        var spread = 0.0
        for i in 0..<count {
            let r = Double(bytes[i * 4]), g = Double(bytes[i * 4 + 1]), b = Double(bytes[i * 4 + 2])
            levels[i] = UInt8(min(255, max(0, 0.2126 * r + 0.7152 * g + 0.0722 * b)))
            sum += SIMD3(r, g, b)
            spread += max(r, g, b) - min(r, g, b)
        }
        levels.sort()
        func percentile(_ p: Double) -> Double { Double(levels[min(count - 1, Int(p * Double(count)))]) / 255 }
        return Measure(dark: percentile(0.05), middle: percentile(0.5), light: percentile(0.95),
                       mean: sum / Double(count) / 255, colour: spread / Double(count) / 255)
    }

    /// A first guess for the picture: the white balance toward neutral, the middle toward a pleasant level, the dark and light
    /// ends toward real black and white, and some contrast when the picture is flat. The person goes on from here.
    static func automatic(for measure: Measure, from recipe: CameraLUTRecipe = CameraLUTRecipe()) -> CameraLUTRecipe {
        func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { min(max(value, low), high) }
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        var out = recipe
        // Exposure moves half way to the target in stops, so a dark night picture is not turned into day.
        let target = linear(0.45), now = max(linear(measure.middle), 0.002)
        out.exposure = clamp(0.5 * log2(target / now), -1, 1)
        // Warmer when the picture leans blue, cooler when it leans red; magenta or green likewise.
        out.warmth = clamp((measure.mean.z - measure.mean.x) * 0.1, -0.04...0.04)
        out.tint = clamp((measure.mean.y - (measure.mean.x + measure.mean.z) / 2) * 0.1, -0.04...0.04)
        out.shadows = clamp(-(measure.dark - 0.03) * 0.4, -0.1...0.1)
        out.highlights = clamp((0.92 - measure.light) * 0.3, -0.1...0.1)
        let spread = measure.light - measure.dark
        out.contrast = clamp((0.75 - spread) * 0.5, -0.2...0.3)
        out.baseChroma = measure.colour < 0.1 ? 1.12 : (measure.colour > 0.35 ? 0.94 : 1)
        return sanitized(out)
    }
}
