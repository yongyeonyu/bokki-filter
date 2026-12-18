import CameraLUTRender
import CoreImage
import SwiftUI
import UIKit

/// What a look does, measured through the look itself: the graded picture's histogram, vectorscope and
/// main colours, the look's tone curves, and a colour spectrum before and after it.
struct LookScopes: Sendable {
    struct Dot: Sendable {
        let x, y, weight: Float
        let color: SIMD3<Float>
    }

    /// The untouched picture's brightness, drawn behind the graded one on the same scale.
    var plainLuma: [Float] = []
    var luma: [Float] = []
    var red: [Float] = []
    var green: [Float] = []
    var blue: [Float] = []
    var clipLow: Float = 0
    var clipHigh: Float = 0
    var dots: [Dot] = []
    var palette: [SIMD3<Float>] = []
    var curves: [[Float]] = [[], [], []]
    var spectrumBefore: UIImage?
    var spectrumAfter: UIImage?

    /// Reads an image's pixels in sRGB.
    static func pixels(_ image: CIImage, context: CIContext) -> (bytes: [UInt8], width: Int, height: Int)? {
        let extent = image.extent
        // An image without bounds (a colour fill) cannot be read, and a fractional extent is read whole pixels outward, as the
        // renderer does, so that the buffer is never smaller than what is written.
        guard !extent.isInfinite, !extent.isNull, !extent.isEmpty else { return nil }
        let bounds = extent.integral
        let width = Int(bounds.width), height = Int(bounds.height)
        guard width > 0, height > 0, width * height <= 16_000_000, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        context.render(image, toBitmap: &bytes, rowBytes: width * 4, bounds: bounds, format: .RGBA8, colorSpace: space)
        return (bytes, width, height)
    }

    /// A one-row picture from RGB rows, in sRGB, to send through a look.
    static func strip(_ colors: [SIMD3<Float>]) -> CIImage? {
        guard !colors.isEmpty, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8]()
        for color in colors { bytes += [UInt8(color.x * 255), UInt8(color.y * 255), UInt8(color.z * 255), 255] }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: colors.count * 4,
                       size: CGSize(width: colors.count, height: 1), format: .RGBA8, colorSpace: space)
    }

    static var greyRamp: [SIMD3<Float>] { (0..<64).map { SIMD3(repeating: Float($0) / 63) } }

    static var hueRamp: [SIMD3<Float>] {
        (0..<180).map { index in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            UIColor(hue: CGFloat(index) / 180, saturation: 0.8, brightness: 0.85, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: nil)
            return SIMD3(Float(r), Float(g), Float(b))
        }
    }

    /// `plain` is the untouched picture's pixels. Everything shares one scale, so a change in strength
    /// moves the lines against the untouched picture instead of being scaled away.
    mutating func measure(bytes: [UInt8], plain: [UInt8]) {
        let bins = 64
        var plainCounts = [Int](repeating: 0, count: bins)
        for offset in stride(from: 0, to: plain.count, by: 4) {
            let y = 0.2126 * Float(plain[offset]) + 0.7152 * Float(plain[offset + 1]) + 0.0722 * Float(plain[offset + 2])
            plainCounts[min(bins - 1, Int(y / 255 * Float(bins)))] += 1
        }
        var counts = [[Int]](repeating: [Int](repeating: 0, count: bins), count: 4)
        var scope = [Int: (count: Int, sum: SIMD3<Float>)]()
        var buckets = [Int: (count: Int, sum: SIMD3<Float>)]()
        var low = 0, high = 0, total = 0
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let r = Float(bytes[offset]) / 255, g = Float(bytes[offset + 1]) / 255, b = Float(bytes[offset + 2]) / 255
            let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let color = SIMD3(r, g, b)
            counts[0][min(bins - 1, Int(y * Float(bins)))] += 1
            counts[1][min(bins - 1, Int(r * Float(bins)))] += 1
            counts[2][min(bins - 1, Int(g * Float(bins)))] += 1
            counts[3][min(bins - 1, Int(b * Float(bins)))] += 1
            if y < 0.01 { low += 1 }
            if y > 0.99 { high += 1 }
            total += 1
            let cb = 0.5 - 0.1146 * r - 0.3854 * g + 0.5 * b, cr = 0.5 + 0.5 * r - 0.4542 * g - 0.0458 * b
            let key = Int(cb * 47) * 48 + Int(cr * 47)
            let held = scope[key] ?? (0, .zero)
            scope[key] = (held.count + 1, held.sum + color)
            let bucket = Int(r * 5.99) * 36 + Int(g * 5.99) * 6 + Int(b * 5.99)
            let kept = buckets[bucket] ?? (0, .zero)
            buckets[bucket] = (kept.count + 1, kept.sum + color)
        }
        guard total > 0 else { return }
        // As in BOKKI CAM: the tallest interior bin sets the scale, so a clipped end does not flatten the rest.
        let peak = Float(max((counts + [plainCounts]).flatMap { $0.dropFirst().dropLast() }.max() ?? 1, 1)) * 1.15
        func normalized(_ values: [Int]) -> [Float] { values.map { min(Float($0) / peak, 1) } }
        plainLuma = normalized(plainCounts)
        luma = normalized(counts[0])
        red = normalized(counts[1])
        green = normalized(counts[2])
        blue = normalized(counts[3])
        clipLow = Float(low) / Float(total)
        clipHigh = Float(high) / Float(total)
        let densest = Float(scope.values.map(\.count).max() ?? 1)
        dots = scope.map { key, value in
            Dot(x: Float(key / 48) / 47, y: Float(key % 48) / 47,
                weight: min(1, 0.25 + Float(value.count) / densest * 3), color: value.sum / Float(value.count))
        }
        // The most used colours, skipping any too close to one already taken.
        var picked: [SIMD3<Float>] = []
        for entry in buckets.values.sorted(by: { $0.count > $1.count }) {
            let color = entry.sum / Float(entry.count)
            let difference = picked.map { abs($0.x - color.x) + abs($0.y - color.y) + abs($0.z - color.z) }.min() ?? 1
            if difference > 0.22 { picked.append(color) }
            if picked.count == 6 { break }
        }
        palette = picked
    }
}

#if DEBUG
extension LookScopes {
    /// `-BokkiDumpScopes` writes what the graphs were given to `Documents/scopes-log.txt`, one line per measure.
    func dumpIfAsked(look: String, strength: Double, usesFaces: Bool, cancelled: Bool) {
        guard ProcessInfo.processInfo.arguments.contains("-BokkiDumpScopes"),
              let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("scopes-log.txt") else { return }
        func round(_ values: [Float]) -> [Double] { values.map { (Double($0) * 1000).rounded() / 1000 } }
        let text = "\(look) strength=\(strength) faces=\(usesFaces) cancelled=\(cancelled) luma=\(round(luma)) red=\(round(red)) curveR=\(round(curves[0])) palette=\(palette.map { round([$0.x, $0.y, $0.z]) })\n"
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + text).write(to: url, atomically: true, encoding: .utf8)
    }
}
#endif

private extension SIMD3<Float> {
    var swatch: Color { Color(.sRGB, red: Double(x), green: Double(y), blue: Double(z), opacity: 1) }
}

private let scopeRed = Color(red: 0.93, green: 0.30, blue: 0.36)
private let scopeGreen = Color(red: 0.26, green: 0.70, blue: 0.42)
private let scopeBlue = Color(red: 0.26, green: 0.48, blue: 0.92)

struct LookScopesView: View {
    let scopes: LookScopes?
    let ink: Color
    var compact = false

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                tile("Histogram", label: "Histogram of the picture with this look") { Canvas { histogram(&$0, $1) } }
                tile("Vectorscope", label: "Vectorscope of the picture's colours") { Canvas { vectorscope(&$0, $1) } }
                tile("Curves", label: "Curves of this look") { Canvas { curves(&$0, $1) } }
            }
            .frame(height: compact ? 46 : 66)
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    spectrum(scopes?.spectrumBefore)
                    spectrum(scopes?.spectrumAfter)
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityLabel("Colour spectrum before and after this look")
                HStack(spacing: 3) {
                    ForEach(Array((scopes?.palette ?? []).enumerated()), id: \.offset) { _, color in
                        Circle().fill(color.swatch).frame(width: 14, height: 14)
                            .overlay { Circle().stroke(ink.opacity(0.12), lineWidth: 0.5) }
                    }
                }
                .frame(width: 106, alignment: .trailing)
                .accessibilityHidden(true)
            }
            .frame(height: 18)
        }
    }

    private func spectrum(_ image: UIImage?) -> some View {
        ZStack {
            ink.opacity(0.06)
            if let image { Image(uiImage: image).resizable().interpolation(.medium) }
        }
    }

    private func tile<Content: View>(_ title: String, label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(ink.opacity(0.78))
                .lineLimit(1).minimumScaleFactor(0.8)
            content()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .padding(6)
        .background(.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(ink.opacity(0.10), lineWidth: 1) }
    }

    private func grid(_ context: inout GraphicsContext, _ size: CGSize) {
        for step in 0...4 {
            var line = Path()
            let x = size.width * CGFloat(step) / 4
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(ink.opacity(0.08)), lineWidth: 0.5)
        }
    }

    private func line(_ values: [Float], _ size: CGSize) -> Path {
        var path = Path()
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1)),
                                y: size.height * (1 - CGFloat(value)))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func histogram(_ context: inout GraphicsContext, _ size: CGSize) {
        grid(&context, size)
        guard let scopes, !scopes.luma.isEmpty else { return }
        var fill = line(scopes.plainLuma, size)
        fill.addLine(to: CGPoint(x: size.width, y: size.height))
        fill.addLine(to: CGPoint(x: 0, y: size.height))
        fill.closeSubpath()
        context.fill(fill, with: .color(ink.opacity(0.14)))
        context.stroke(line(scopes.red, size), with: .color(scopeRed), lineWidth: 0.9)
        context.stroke(line(scopes.green, size), with: .color(scopeGreen), lineWidth: 0.9)
        context.stroke(line(scopes.blue, size), with: .color(scopeBlue), lineWidth: 0.9)
        if scopes.clipLow > 0.005 { context.fill(Path(CGRect(x: 0, y: 0, width: 2, height: size.height)), with: .color(scopeBlue)) }
        if scopes.clipHigh > 0.005 { context.fill(Path(CGRect(x: size.width - 2, y: 0, width: 2, height: size.height)), with: .color(scopeRed)) }
    }

    private func vectorscope(_ context: inout GraphicsContext, _ size: CGSize) {
        let side = min(size.width, size.height)
        let plot = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
        context.stroke(Path(ellipseIn: plot), with: .color(ink.opacity(0.18)), lineWidth: 0.5)
        var cross = Path()
        cross.move(to: CGPoint(x: plot.midX, y: plot.minY))
        cross.addLine(to: CGPoint(x: plot.midX, y: plot.maxY))
        cross.move(to: CGPoint(x: plot.minX, y: plot.midY))
        cross.addLine(to: CGPoint(x: plot.maxX, y: plot.midY))
        context.stroke(cross, with: .color(ink.opacity(0.1)), lineWidth: 0.5)
        // The usual skin-tone line.
        var skin = Path()
        skin.move(to: CGPoint(x: plot.midX, y: plot.midY))
        skin.addLine(to: CGPoint(x: plot.midX - side * 0.27, y: plot.midY - side * 0.4))
        context.stroke(skin, with: .color(scopeRed.opacity(0.35)), lineWidth: 0.5)
        for dot in scopes?.dots ?? [] {
            let x = plot.minX + side * CGFloat(dot.x), y = plot.maxY - side * CGFloat(dot.y)
            context.fill(Path(CGRect(x: x - 1, y: y - 1, width: 2, height: 2)),
                         with: .color(dot.color.swatch.opacity(Double(dot.weight))))
        }
    }

    private func curves(_ context: inout GraphicsContext, _ size: CGSize) {
        grid(&context, size)
        var straight = Path()
        straight.move(to: CGPoint(x: 0, y: size.height))
        straight.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(straight, with: .color(ink.opacity(0.14)), lineWidth: 0.5)
        guard let scopes, scopes.curves[0].count > 1 else { return }
        for (values, color) in zip(scopes.curves, [scopeRed, scopeGreen, scopeBlue]) {
            context.stroke(line(values, size), with: .color(color), lineWidth: 1)
        }
    }
}
