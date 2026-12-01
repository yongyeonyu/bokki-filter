import CoreGraphics
import Foundation

/// A picture as 8-bit RGBA bytes, rows from the top: what the retouch tools change in place (2026-12-01).
struct PixelImage: Equatable {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int, bytes: [UInt8]) {
        precondition(bytes.count == width * height * 4)
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    init(width: Int, height: Int, fill: (r: UInt8, g: UInt8, b: UInt8) = (0, 0, 0)) {
        self.width = width
        self.height = height
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) { bytes[i * 4] = fill.r; bytes[i * 4 + 1] = fill.g; bytes[i * 4 + 2] = fill.b }
        self.bytes = bytes
    }

    /// The picture drawn into RGBA bytes in `space` (Display P3 keeps a wide-gamut photo's colours).
    init?(_ image: CGImage, space: CGColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!) {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, bytes: bytes)
    }

    func cgImage(space: CGColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    @inline(__always) func index(_ x: Int, _ y: Int) -> Int { (y * width + x) * 4 }

    /// The part inside `rect` (pixels, rows from the top), as its own picture.
    func cropped(to rect: PixelRect) -> PixelImage {
        var out = [UInt8](repeating: 255, count: rect.width * rect.height * 4)
        for row in 0..<rect.height {
            let from = index(rect.x, rect.y + row), to = row * rect.width * 4
            out[to..<(to + rect.width * 4)] = bytes[from..<(from + rect.width * 4)]
        }
        return PixelImage(width: rect.width, height: rect.height, bytes: out)
    }

    /// `piece` laid back at `rect`'s corner.
    mutating func paste(_ piece: PixelImage, at rect: PixelRect) {
        for row in 0..<rect.height {
            let to = index(rect.x, rect.y + row), from = row * rect.width * 4
            bytes[to..<(to + rect.width * 4)] = piece.bytes[from..<(from + rect.width * 4)]
        }
    }
}

/// A rectangle of whole pixels, rows from the top.
struct PixelRect: Equatable, Hashable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    var isEmpty: Bool { width <= 0 || height <= 0 }
    var maxX: Int { x + width }
    var maxY: Int { y + height }
}

/// A grey mask the size of a picture: 0 keeps the pixel, 1 marks it for filling.
struct MaskPlane: Equatable {
    let width: Int
    let height: Int
    var values: [Float]

    init(width: Int, height: Int, values: [Float]? = nil) {
        self.width = width
        self.height = height
        self.values = values ?? [Float](repeating: 0, count: width * height)
    }

    subscript(x: Int, y: Int) -> Float {
        get { values[y * width + x] }
        set { values[y * width + x] = newValue }
    }

    /// Nothing is marked (nothing above `threshold`).
    func isEmpty(threshold: Float = 0.5) -> Bool { !values.contains { $0 > threshold } }

    /// The smallest rectangle round every marked pixel; nil when none is marked.
    func bounds(threshold: Float = 0.5) -> PixelRect? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where values[y * width + x] > threshold {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return PixelRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    /// A round dab of `radius` pixels at `center`, solid to 80% of the radius and soft to the edge; the larger value wins.
    mutating func dab(at center: CGPoint, radius: CGFloat) {
        let r = max(0.5, radius)
        let x0 = max(0, Int((center.x - r).rounded(.down))), x1 = min(width - 1, Int((center.x + r).rounded(.up)))
        let y0 = max(0, Int((center.y - r).rounded(.down))), y1 = min(height - 1, Int((center.y + r).rounded(.up)))
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 {
            for x in x0...x1 {
                let d = hypot(CGFloat(x) + 0.5 - center.x, CGFloat(y) + 0.5 - center.y) / r
                guard d < 1 else { continue }
                let v = Float(d < 0.8 ? 1 : (1 - d) / 0.2)
                if v > self[x, y] { self[x, y] = v }
            }
        }
    }

    /// A stroke: dabs every quarter radius along the points.
    mutating func stroke(_ points: [CGPoint], radius: CGFloat) {
        guard let first = points.first else { return }
        dab(at: first, radius: radius)
        var last = first
        for point in points.dropFirst() {
            let steps = max(1, Int((hypot(point.x - last.x, point.y - last.y) / max(1, radius * 0.25)).rounded(.up)))
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                dab(at: CGPoint(x: last.x + (point.x - last.x) * t, y: last.y + (point.y - last.y) * t), radius: radius)
            }
            last = point
        }
    }

    /// The inside of a closed loop marked (even-odd), as the Lasso draws it.
    mutating func fill(loop points: [CGPoint]) {
        guard points.count >= 3 else { return }
        for y in 0..<height {
            let cy = CGFloat(y) + 0.5
            var crossings: [CGFloat] = []
            for i in points.indices {
                let a = points[i], b = points[(i + 1) % points.count]
                if (a.y <= cy) != (b.y <= cy) { crossings.append(a.x + (cy - a.y) / (b.y - a.y) * (b.x - a.x)) }
            }
            crossings.sort()
            var i = 0
            while i + 1 < crossings.count {
                let from = max(0, Int(crossings[i].rounded())), to = min(width - 1, Int(crossings[i + 1].rounded()) - 1)
                if from <= to { for x in from...to { self[x, y] = 1 } }
                i += 2
            }
        }
    }

    /// Marked pixels grown by `radius` (a square neighbourhood), so the fill covers a thing's soft edge too.
    func dilated(by radius: Int, threshold: Float = 0.5) -> MaskPlane {
        guard radius > 0 else { return self }
        var rows = MaskPlane(width: width, height: height)
        for y in 0..<height {
            var x = 0
            while x < width {
                if values[y * width + x] > threshold {
                    for nx in max(0, x - radius)...min(width - 1, x + radius) { rows.values[y * width + nx] = 1 }
                }
                x += 1
            }
        }
        var out = MaskPlane(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width where rows.values[y * width + x] > 0 {
                for ny in max(0, y - radius)...min(height - 1, y + radius) { out.values[ny * width + x] = 1 }
            }
        }
        return out
    }
}

/// Filling a marked part of a picture from what is round it, with no model (2026-12-01): a multi-scale PatchMatch
/// (Barnes et al. 2009) with patch voting (Wexler et al. 2007). The marked part's surroundings are cut out with a margin
/// (`fillRegion`), shrunk to at most `workingSide`, filled coarse to fine, and the result is laid back only on the marked
/// pixels with a soft edge. An on-device model was weighed and not shipped (docs/release.md, "지우개 모델").
enum Inpaint {
    /// The longest side the fill works at; a larger region is shrunk first and the fill enlarged back.
    static let workingSide = 768
    /// Patch half-size: 7 × 7 patches.
    static let patchRadius = 3

    /// The rectangle a fill reads from: the marked part's bounds grown by `margin` × its larger side (at least `minimum`
    /// pixels), held inside the picture. nil when nothing is marked.
    static func fillRegion(marked: PixelRect?, imageWidth: Int, imageHeight: Int, margin: Double = 1.0, minimum: Int = 24) -> PixelRect? {
        guard let marked, !marked.isEmpty, imageWidth > 0, imageHeight > 0 else { return nil }
        let grow = max(minimum, Int((Double(max(marked.width, marked.height)) * margin).rounded()))
        let x0 = max(0, marked.x - grow), y0 = max(0, marked.y - grow)
        let x1 = min(imageWidth, marked.maxX + grow), y1 = min(imageHeight, marked.maxY + grow)
        return PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// How much a region of `width` × `height` is shrunk to be filled: 1 or less.
    static func workingScale(width: Int, height: Int, side: Int = workingSide) -> Double {
        let long = max(width, height)
        return long > side ? Double(side) / Double(long) : 1
    }

    /// Fills the marked pixels of `image` from their surroundings. Returns the rectangle that changed (nil: nothing marked, or
    /// nothing round it to fill from).
    @discardableResult
    static func fill(_ image: inout PixelImage, mask: MaskPlane, side: Int = workingSide, seed: UInt64 = 0x5EED) -> PixelRect? {
        precondition(mask.width == image.width && mask.height == image.height)
        let grown = mask.dilated(by: 2)
        guard let region = fillRegion(marked: grown.bounds(), imageWidth: image.width, imageHeight: image.height) else { return nil }
        let crop = image.cropped(to: region)
        var hole = [Bool](repeating: false, count: region.width * region.height)
        for y in 0..<region.height {
            for x in 0..<region.width { hole[y * region.width + x] = grown[region.x + x, region.y + y] > 0.5 }
        }
        // Everything marked: there is nothing to fill from.
        guard hole.contains(false) else { return nil }
        let scale = workingScale(width: region.width, height: region.height, side: side)
        let ww = max(8, Int((Double(region.width) * scale).rounded())), wh = max(8, Int((Double(region.height) * scale).rounded()))
        var plane = Plane(from: crop, width: ww, height: wh)
        let small = Plane.shrunk(hole: hole, from: region.width, region.height, to: ww, wh)
        guard small.contains(false) else { return nil }
        var random = SplitMix(seed: seed)
        PatchMatchFill.run(&plane, hole: small, random: &random)
        // Back to full size, on the marked pixels only, with the mask's own soft edge.
        let soft = mask.dilated(by: 1)
        var out = crop
        for y in 0..<region.height {
            for x in 0..<region.width {
                let gx = region.x + x, gy = region.y + y
                let a = min(1, max(grown[gx, gy] > 0.5 ? 1 : 0, soft[gx, gy]))
                guard a > 0 else { continue }
                let filled = plane.sample(x: (Double(x) + 0.5) * Double(ww) / Double(region.width) - 0.5,
                                          y: (Double(y) + 0.5) * Double(wh) / Double(region.height) - 0.5)
                let i = (y * region.width + x) * 4
                for c in 0..<3 {
                    let old = Float(out.bytes[i + c])
                    out.bytes[i + c] = UInt8(max(0, min(255, (old + (filled[c] * 255 - old) * a).rounded())))
                }
            }
        }
        image.paste(out, at: region)
        return region
    }
}

/// A small float RGB picture the fill works on.
struct Plane {
    let width: Int
    let height: Int
    var rgb: [Float]

    init(width: Int, height: Int, rgb: [Float]) { self.width = width; self.height = height; self.rgb = rgb }

    /// `image` shrunk (box average) or kept to `width` × `height`.
    init(from image: PixelImage, width: Int, height: Int) {
        self.width = width
        self.height = height
        var rgb = [Float](repeating: 0, count: width * height * 3)
        let sx = Double(image.width) / Double(width), sy = Double(image.height) / Double(height)
        for y in 0..<height {
            let y0 = Int(Double(y) * sy), y1 = max(y0 + 1, min(image.height, Int(Double(y + 1) * sy)))
            for x in 0..<width {
                let x0 = Int(Double(x) * sx), x1 = max(x0 + 1, min(image.width, Int(Double(x + 1) * sx)))
                var sum: (Float, Float, Float) = (0, 0, 0)
                for yy in y0..<y1 {
                    for xx in x0..<x1 {
                        let i = image.index(xx, yy)
                        sum.0 += Float(image.bytes[i]); sum.1 += Float(image.bytes[i + 1]); sum.2 += Float(image.bytes[i + 2])
                    }
                }
                let n = Float((y1 - y0) * (x1 - x0)) * 255
                let o = (y * width + x) * 3
                rgb[o] = sum.0 / n; rgb[o + 1] = sum.1 / n; rgb[o + 2] = sum.2 / n
            }
        }
        self.rgb = rgb
    }

    /// A hole shrunk: a small pixel is a hole if any of the pixels it covers is.
    static func shrunk(hole: [Bool], from width: Int, _ height: Int, to w: Int, _ h: Int) -> [Bool] {
        if w == width, h == height { return hole }
        var out = [Bool](repeating: false, count: w * h)
        let sx = Double(width) / Double(w), sy = Double(height) / Double(h)
        for y in 0..<h {
            let y0 = Int(Double(y) * sy), y1 = max(y0 + 1, min(height, Int((Double(y + 1) * sy).rounded(.up))))
            for x in 0..<w {
                let x0 = Int(Double(x) * sx), x1 = max(x0 + 1, min(width, Int((Double(x + 1) * sx).rounded(.up))))
                var any = false
                for yy in y0..<y1 where !any { for xx in x0..<x1 where hole[yy * width + xx] { any = true; break } }
                out[y * w + x] = any
            }
        }
        return out
    }

    /// Bilinear sample, held inside.
    func sample(x: Double, y: Double) -> [Float] {
        let cx = min(Double(width - 1), max(0, x)), cy = min(Double(height - 1), max(0, y))
        let x0 = Int(cx), y0 = Int(cy), x1 = min(width - 1, x0 + 1), y1 = min(height - 1, y0 + 1)
        let fx = Float(cx - Double(x0)), fy = Float(cy - Double(y0))
        var out = [Float](repeating: 0, count: 3)
        for c in 0..<3 {
            let a = rgb[(y0 * width + x0) * 3 + c], b = rgb[(y0 * width + x1) * 3 + c]
            let d = rgb[(y1 * width + x0) * 3 + c], e = rgb[(y1 * width + x1) * 3 + c]
            out[c] = (a * (1 - fx) + b * fx) * (1 - fy) + (d * (1 - fx) + e * fx) * fy
        }
        return out
    }

    /// Half the size, box averaged (an odd last row or column is averaged on its own).
    func halved() -> Plane {
        let w = max(1, width / 2), h = max(1, height / 2)
        var out = [Float](repeating: 0, count: w * h * 3)
        for y in 0..<h {
            for x in 0..<w {
                for c in 0..<3 {
                    var sum: Float = 0
                    var n: Float = 0
                    for dy in 0..<2 { for dx in 0..<2 {
                        let sx = min(width - 1, x * 2 + dx), sy = min(height - 1, y * 2 + dy)
                        sum += rgb[(sy * width + sx) * 3 + c]; n += 1
                    } }
                    out[(y * w + x) * 3 + c] = sum / n
                }
            }
        }
        return Plane(width: w, height: h, rgb: out)
    }
}

/// A small, repeatable random source (the same marks fill the same way every time).
struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// The coarse-to-fine PatchMatch fill itself.
enum PatchMatchFill {
    static func run(_ plane: inout Plane, hole: [Bool], random: inout SplitMix) {
        // The pyramid: halve until the hole is a few pixels across or the picture is small.
        var planes = [plane]
        var holes = [hole]
        while let last = planes.last, min(last.width, last.height) > 24, planes.count < 6 {
            let next = last.halved()
            holes.append(Plane.shrunk(hole: holes[holes.count - 1], from: last.width, last.height, to: next.width, next.height))
            planes.append(next)
            if !holes[holes.count - 1].contains(true) { break }
        }
        // Coarsest: the hole is first filled by spreading its edge inwards.
        var level = planes.count - 1
        var current = planes[level]
        spread(&current, hole: holes[level])
        var field: [Int32]? = nil
        while level >= 0 {
            let iterations = level == planes.count - 1 ? 6 : 3
            for _ in 0..<iterations {
                field = nearest(current, hole: holes[level], start: field, random: &random)
                vote(&current, hole: holes[level], field: field!)
            }
            guard level > 0 else { break }
            // Up one level: the known pixels from the finer picture, the hole from this one enlarged.
            let finer = planes[level - 1]
            var up = finer
            for y in 0..<finer.height {
                for x in 0..<finer.width where holes[level - 1][y * finer.width + x] {
                    let s = current.sample(x: (Double(x) + 0.5) * Double(current.width) / Double(finer.width) - 0.5,
                                           y: (Double(y) + 0.5) * Double(current.height) / Double(finer.height) - 0.5)
                    for c in 0..<3 { up.rgb[(y * finer.width + x) * 3 + c] = s[c] }
                }
            }
            field = upscaledField(field!, from: current, to: finer)
            current = up
            level -= 1
        }
        plane = current
    }

    /// Onion peel: each hole pixel next to a known one takes their average, ring by ring.
    static func spread(_ plane: inout Plane, hole: [Bool]) {
        var unknown = hole
        var remaining = unknown.filter { $0 }.count
        let w = plane.width, h = plane.height
        while remaining > 0 {
            var ring: [(Int, [Float])] = []
            for y in 0..<h {
                for x in 0..<w where unknown[y * w + x] {
                    var sum: [Float] = [0, 0, 0]
                    var n: Float = 0
                    for dy in -1...1 { for dx in -1...1 {
                        let nx = x + dx, ny = y + dy
                        guard nx >= 0, ny >= 0, nx < w, ny < h, !unknown[ny * w + nx] else { continue }
                        for c in 0..<3 { sum[c] += plane.rgb[(ny * w + nx) * 3 + c] }
                        n += 1
                    } }
                    if n > 0 { ring.append((y * w + x, sum.map { $0 / n })) }
                }
            }
            guard !ring.isEmpty else { break }
            for (i, colour) in ring {
                for c in 0..<3 { plane.rgb[i * 3 + c] = colour[c] }
                unknown[i] = false
            }
            remaining -= ring.count
        }
    }

    /// Where a patch may be copied from: its whole 7 × 7 lies inside the picture and outside the hole.
    static func sources(_ plane: Plane, hole: [Bool]) -> [Bool] {
        let r = Inpaint.patchRadius, w = plane.width, h = plane.height
        var ok = [Bool](repeating: false, count: w * h)
        // A pixel is a source if no hole pixel lies within r of it: a box count of hole pixels.
        var integral = [Int32](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h {
            var row: Int32 = 0
            for x in 0..<w {
                row += hole[y * w + x] ? 1 : 0
                integral[(y + 1) * (w + 1) + x + 1] = integral[y * (w + 1) + x + 1] + row
            }
        }
        for y in r..<max(r, h - r) {
            for x in r..<max(r, w - r) {
                let x0 = x - r, y0 = y - r, x1 = x + r + 1, y1 = y + r + 1
                let count = integral[y1 * (w + 1) + x1] - integral[y0 * (w + 1) + x1] - integral[y1 * (w + 1) + x0] + integral[y0 * (w + 1) + x0]
                ok[y * w + x] = count == 0
            }
        }
        return ok
    }

    /// The patches that touch the hole: every pixel within r of a hole pixel.
    static func targets(_ plane: Plane, hole: [Bool]) -> [Int] {
        let r = Inpaint.patchRadius, w = plane.width, h = plane.height
        var near = [Bool](repeating: false, count: w * h)
        for y in 0..<h {
            for x in 0..<w where hole[y * w + x] {
                for ny in max(0, y - r)...min(h - 1, y + r) { for nx in max(0, x - r)...min(w - 1, x + r) { near[ny * w + nx] = true } }
            }
        }
        return near.indices.filter { near[$0] }
    }

    @inline(__always)
    static func distance(_ plane: Plane, _ a: Int, _ b: Int, limit: Float) -> Float {
        let r = Inpaint.patchRadius, w = plane.width, h = plane.height
        let ax = a % w, ay = a / w, bx = b % w, by = b / w
        var sum: Float = 0
        var n: Float = 0
        for dy in -r...r {
            let py = ay + dy, qy = by + dy
            guard py >= 0, py < h, qy >= 0, qy < h else { continue }
            for dx in -r...r {
                let px = ax + dx, qx = bx + dx
                guard px >= 0, px < w, qx >= 0, qx < w else { continue }
                let p = (py * w + px) * 3, q = (qy * w + qx) * 3
                let d0 = plane.rgb[p] - plane.rgb[q], d1 = plane.rgb[p + 1] - plane.rgb[q + 1], d2 = plane.rgb[p + 2] - plane.rgb[q + 2]
                sum += d0 * d0 + d1 * d1 + d2 * d2
                n += 1
            }
            if n > 0, sum / n > limit { return .infinity }
        }
        return n > 0 ? sum / n : .infinity
    }

    /// For each target patch, the most alike source patch (propagation and random search).
    static func nearest(_ plane: Plane, hole: [Bool], start: [Int32]?, random: inout SplitMix) -> [Int32] {
        let w = plane.width, h = plane.height
        let ok = sources(plane, hole: hole)
        let pool = ok.indices.filter { ok[$0] }
        var field = start ?? [Int32](repeating: -1, count: w * h)
        guard !pool.isEmpty else { return field }
        let targets = targets(plane, hole: hole)
        var cost = [Float](repeating: .infinity, count: w * h)
        for t in targets {
            if field[t] < 0 || !ok[Int(field[t])] { field[t] = Int32(pool[Int.random(in: 0..<pool.count, using: &random)]) }
            cost[t] = distance(plane, t, Int(field[t]), limit: .infinity)
        }
        for pass in 0..<4 {
            let forward = pass % 2 == 0
            let order = forward ? targets : Array(targets.reversed())
            let step = forward ? -1 : 1
            for t in order {
                let tx = t % w, ty = t / w
                // Propagation: the neighbour's match, moved by one.
                for (nx, ny) in [(tx + step, ty), (tx, ty + step)] {
                    guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                    let n = ny * w + nx
                    guard field[n] >= 0 else { continue }
                    let m = Int(field[n]), mx = m % w - (nx - tx), my = m / w - (ny - ty)
                    guard mx >= 0, mx < w, my >= 0, my < h else { continue }
                    let candidate = my * w + mx
                    guard ok[candidate] else { continue }
                    let d = distance(plane, t, candidate, limit: cost[t])
                    if d < cost[t] { cost[t] = d; field[t] = Int32(candidate) }
                }
                // Random search round the best, in shrinking windows.
                var radius = max(w, h)
                let best = Int(field[t])
                while radius >= 1 {
                    let bx = best % w, by = best / w
                    let cx = min(w - 1, max(0, bx + Int.random(in: -radius...radius, using: &random)))
                    let cy = min(h - 1, max(0, by + Int.random(in: -radius...radius, using: &random)))
                    let candidate = cy * w + cx
                    if ok[candidate] {
                        let d = distance(plane, t, candidate, limit: cost[t])
                        if d < cost[t] { cost[t] = d; field[t] = Int32(candidate) }
                    }
                    radius /= 2
                }
            }
        }
        return field
    }

    /// Each hole pixel becomes the average of what every patch over it would put there.
    static func vote(_ plane: inout Plane, hole: [Bool], field: [Int32]) {
        let r = Inpaint.patchRadius, w = plane.width, h = plane.height
        var sum = [Float](repeating: 0, count: w * h * 3)
        var weight = [Float](repeating: 0, count: w * h)
        for t in field.indices where field[t] >= 0 {
            let tx = t % w, ty = t / w, m = Int(field[t]), mx = m % w, my = m / w
            for dy in -r...r {
                let py = ty + dy, qy = my + dy
                guard py >= 0, py < h, qy >= 0, qy < h else { continue }
                for dx in -r...r {
                    let px = tx + dx, qx = mx + dx
                    guard px >= 0, px < w, qx >= 0, qx < w else { continue }
                    let p = py * w + px
                    guard hole[p] else { continue }
                    let q = (qy * w + qx) * 3
                    sum[p * 3] += plane.rgb[q]; sum[p * 3 + 1] += plane.rgb[q + 1]; sum[p * 3 + 2] += plane.rgb[q + 2]
                    weight[p] += 1
                }
            }
        }
        for p in 0..<(w * h) where hole[p] && weight[p] > 0 {
            for c in 0..<3 { plane.rgb[p * 3 + c] = sum[p * 3 + c] / weight[p] }
        }
    }

    /// A match field doubled for the next finer level.
    static func upscaledField(_ field: [Int32], from coarse: Plane, to fine: Plane) -> [Int32] {
        var out = [Int32](repeating: -1, count: fine.width * fine.height)
        let sx = Double(coarse.width) / Double(fine.width), sy = Double(coarse.height) / Double(fine.height)
        for y in 0..<fine.height {
            for x in 0..<fine.width {
                let cx = min(coarse.width - 1, Int(Double(x) * sx)), cy = min(coarse.height - 1, Int(Double(y) * sy))
                let m = field[cy * coarse.width + cx]
                guard m >= 0 else { continue }
                let mx = Int(m) % coarse.width, my = Int(m) / coarse.width
                let fx = min(fine.width - 1, Int(Double(mx) / sx) + (x - Int(Double(cx) / sx)))
                let fy = min(fine.height - 1, Int(Double(my) / sy) + (y - Int(Double(cy) / sy)))
                out[y * fine.width + x] = Int32(max(0, fy) * fine.width + max(0, fx))
            }
        }
        return out
    }
}

/// The blemish tool (2026-12-01): a tapped spot is filled from the skin round it with the eraser's PatchMatch fill, on a small
/// region round the spot. (A single copied patch, tried first, carried hair or shadow from beside the spot in as a coloured disc.)
enum SpotHeal {
    /// The rectangle read for a spot of `radius` at `center`: three radii round it, inside the picture.
    static func region(center: CGPoint, radius: CGFloat, width: Int, height: Int) -> PixelRect? {
        let r = max(2, radius)
        let spot = PixelRect(x: Int((center.x - r).rounded(.down)), y: Int((center.y - r).rounded(.down)),
                             width: Int((r * 2).rounded(.up)) + 1, height: Int((r * 2).rounded(.up)) + 1)
        return Inpaint.fillRegion(marked: spot, imageWidth: width, imageHeight: height, margin: 1.5, minimum: 8)
    }

    /// The spot at `center` (pixels, rows from the top) of `radius` pixels filled. Returns the rectangle that changed.
    @discardableResult
    static func heal(_ image: inout PixelImage, center: CGPoint, radius: CGFloat) -> PixelRect? {
        guard let region = region(center: center, radius: radius, width: image.width, height: image.height) else { return nil }
        var crop = image.cropped(to: region)
        var mask = MaskPlane(width: region.width, height: region.height)
        mask.dab(at: CGPoint(x: center.x - CGFloat(region.x), y: center.y - CGFloat(region.y)), radius: max(2, radius))
        guard Inpaint.fill(&crop, mask: mask) != nil else { return nil }
        image.paste(crop, at: region)
        return region
    }
}

/// Old photo scratches and dust (2026-12-01): thin lines and specks much lighter or darker than what is round them, found by a
/// morphological top-hat on brightness, then filled from the unmarked pixels round each one.
enum Scratches {
    /// How much lighter or darker than its surroundings a pixel must be to count (0…1 of brightness).
    static let contrast: Float = 0.14
    /// At most this share of the photo is taken as scratches; a busier photo raises the bar until it fits.
    static let mostShare = 0.03

    static func luminance(_ image: PixelImage) -> [Float] {
        var out = [Float](repeating: 0, count: image.width * image.height)
        for i in 0..<(image.width * image.height) {
            out[i] = (0.2126 * Float(image.bytes[i * 4]) + 0.7152 * Float(image.bytes[i * 4 + 1]) + 0.0722 * Float(image.bytes[i * 4 + 2])) / 255
        }
        return out
    }

    /// Min (erode) or max (dilate) over a square of `radius`, separably.
    static func extreme(_ values: [Float], width: Int, height: Int, radius: Int, max useMax: Bool) -> [Float] {
        var rows = values
        for y in 0..<height {
            for x in 0..<width {
                var v = values[y * width + x]
                for nx in Swift.max(0, x - radius)...Swift.min(width - 1, x + radius) {
                    let n = values[y * width + nx]
                    v = useMax ? Swift.max(v, n) : Swift.min(v, n)
                }
                rows[y * width + x] = v
            }
        }
        var out = rows
        for y in 0..<height {
            for x in 0..<width {
                var v = rows[y * width + x]
                for ny in Swift.max(0, y - radius)...Swift.min(height - 1, y + radius) {
                    let n = rows[ny * width + x]
                    v = useMax ? Swift.max(v, n) : Swift.min(v, n)
                }
                out[y * width + x] = v
            }
        }
        return out
    }

    /// The scratches and specks of `image`, as a mask of its size. `radius` is the widest line found, in pixels.
    static func find(in image: PixelImage, radius: Int = 3) -> MaskPlane {
        let w = image.width, h = image.height
        let l = luminance(image)
        let opened = extreme(extreme(l, width: w, height: h, radius: radius, max: false), width: w, height: h, radius: radius, max: true)
        let closed = extreme(extreme(l, width: w, height: h, radius: radius, max: true), width: w, height: h, radius: radius, max: false)
        var strength = [Float](repeating: 0, count: w * h)
        for i in 0..<(w * h) { strength[i] = max(l[i] - opened[i], closed[i] - l[i]) }
        let bar = threshold(strength, share: mostShare)
        var mask = MaskPlane(width: w, height: h)
        for i in 0..<(w * h) where strength[i] > bar { mask.values[i] = 1 }
        return mask
    }

    /// The bar a pixel must pass: `contrast`, or higher when more than `share` of the pixels would pass it.
    static func threshold(_ strength: [Float], share: Double) -> Float {
        guard !strength.isEmpty else { return contrast }
        let allowed = Int(Double(strength.count) * share)
        let passing = strength.filter { $0 > contrast }
        guard passing.count > allowed, allowed > 0 else { return contrast }
        return passing.sorted(by: >)[allowed]
    }

    /// Each marked pixel takes the average of the unmarked pixels within `reach` (growing until some are found).
    static func clean(_ image: inout PixelImage, mask: MaskPlane, reach: Int = 8) -> Int {
        let w = image.width, h = image.height
        let marked = mask.dilated(by: 1)
        let before = image
        var changed = 0
        for y in 0..<h {
            for x in 0..<w where marked.values[y * w + x] > 0.5 {
                var radius = 2
                while radius <= reach {
                    var sum: [Float] = [0, 0, 0]
                    var n: Float = 0
                    for ny in max(0, y - radius)...min(h - 1, y + radius) {
                        for nx in max(0, x - radius)...min(w - 1, x + radius) where marked.values[ny * w + nx] <= 0.5 {
                            let i = before.index(nx, ny)
                            sum[0] += Float(before.bytes[i]); sum[1] += Float(before.bytes[i + 1]); sum[2] += Float(before.bytes[i + 2])
                            n += 1
                        }
                    }
                    if n >= 3 {
                        let i = image.index(x, y)
                        for c in 0..<3 { image.bytes[i + c] = UInt8(min(255, max(0, (sum[c] / n).rounded()))) }
                        changed += 1
                        break
                    }
                    radius *= 2
                }
            }
        }
        return changed
    }
}
