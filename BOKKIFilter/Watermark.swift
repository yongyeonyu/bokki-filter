import CoreImage
import ImageIO
import UIKit

/// What a photo saved without an unlock carries: the app's name, the look, and the camera that took it, in the bottom right,
/// in the colours of the picture at that spot (light on dark, dark on light), 70 % opaque.
enum Watermark {
    struct Spec: Equatable, Sendable {
        var lookName: String
        /// "iPhone 15 Pro · 24mm · ƒ/1.8 · 1/120s · ISO 50", whatever the file says; nil when it says nothing.
        var camera: String?

        var title: String { lookName.isEmpty ? "BOKKI Filter" : "BOKKI Filter · \(lookName)" }
    }

    static let opacity = 0.7
    /// Fractions of the picture's short side.
    static let textSize = 0.024
    static let margin = 0.035

    static func spec(lookName: String, properties: [String: Any]) -> Spec {
        Spec(lookName: lookName, camera: cameraLine(from: properties))
    }

    // MARK: Camera line

    static func cameraLine(from properties: [String: Any]) -> String? {
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        var parts: [String] = []
        let make = (tiff[kCGImagePropertyTIFFMake as String] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        let model = (tiff[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        if !model.isEmpty {
            // "Apple iPhone 15 Pro" is just "iPhone 15 Pro".
            let dropsMake = make.isEmpty || make.lowercased() == "apple" || model.lowercased().hasPrefix(make.lowercased())
            parts.append(dropsMake ? model : "\(make) \(model)")
        } else if !make.isEmpty {
            parts.append(make)
        }
        if let focal = number(exif[kCGImagePropertyExifFocalLenIn35mmFilm as String]) ?? number(exif[kCGImagePropertyExifFocalLength as String]),
           focal > 0, let millimetres = whole(focal) {
            parts.append("\(millimetres)mm")
        }
        if let aperture = number(exif[kCGImagePropertyExifFNumber as String]), aperture > 0 {
            parts.append("ƒ/" + String(format: aperture < 10 ? "%.1f" : "%.0f", aperture))
        }
        if let time = number(exif[kCGImagePropertyExifExposureTime as String]), time > 0 {
            if time >= 1 { parts.append(String(format: "%.1fs", time)) } else if let per = whole(1 / time) { parts.append("1/\(per)s") }
        }
        let isoList = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [Any]
        if let iso = number(isoList?.first), iso > 0, let speed = whole(iso) { parts.append("ISO \(speed)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// A number from the file, if it is one a camera could write: finite and under a billion either way (EXIF is not
    /// trusted, and a whole number made from an infinite or huge one would stop the app).
    private static func number(_ value: Any?) -> Double? {
        guard let number = (value as? NSNumber)?.doubleValue, number.isFinite, abs(number) < 1e9 else { return nil }
        return number
    }

    /// `value` rounded to a whole number, or nil when it is not finite or too large to show.
    private static func whole(_ value: Double) -> Int? {
        value.isFinite && abs(value) < 1e9 ? Int(value.rounded()) : nil
    }

    // MARK: Colour

    /// The text colour for the average colour behind it (each 0...1): the same hue, pushed light on a dark spot and dark on a
    /// light one, so it reads without looking like a sticker.
    static func textColor(behind background: (r: Double, g: Double, b: Double)) -> (r: Double, g: Double, b: Double) {
        func clamp(_ value: Double) -> Double { min(max(value.isFinite ? value : 0, 0), 1) }
        let r = clamp(background.r), g = clamp(background.g), b = clamp(background.b)
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if luma > 0.5 { return (r * 0.2, g * 0.2, b * 0.2) }
        return (r + (1 - r) * 0.8, g + (1 - g) * 0.8, b + (1 - b) * 0.8)
    }

    // MARK: Drawing

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The smallest text the mark is drawn in when the picture is small: any picture carries it (대표 2026-11-21).
    static let smallestText: CGFloat = 6

    /// What the mark says on a picture of `extent` and how big: the text size, and the lines (title, camera) at that size.
    /// On a small picture the camera line goes first, then the look's name, then the text shrinks down to `smallestText`
    /// (and, on a very small one, below it to whatever still fits); what still does not fit is cut.
    static func layout(_ spec: Spec, in extent: CGRect) -> (size: CGFloat, edge: CGFloat, lines: [(String, UIFont)]) {
        let short = min(extent.width, extent.height)
        let edge = max(1, short * margin)
        let room = CGSize(width: max(extent.width - 2 * edge, 1), height: max(extent.height - 2 * edge, 1))
        func fonts(_ size: CGFloat) -> (UIFont, UIFont) {
            (UIFont.systemFont(ofSize: size, weight: .bold), UIFont.systemFont(ofSize: size * 0.82, weight: .medium))
        }
        func lines(_ title: String, camera: String?, _ size: CGFloat) -> [(String, UIFont)] {
            let (titleFont, lineFont) = fonts(size)
            return [(title, titleFont)] + (camera.map { [($0, lineFont)] } ?? [])
        }
        func fits(_ lines: [(String, UIFont)]) -> Bool {
            let widest = lines.map { ($0.0 as NSString).size(withAttributes: [.font: $0.1]).width }.max() ?? 0
            let height = lines.map { ceil($0.1.lineHeight) }.reduce(0, +)
            return widest + 2 <= room.width && height <= room.height
        }
        let size = max(10, short * textSize)
        let full = lines(spec.title, camera: spec.camera, size)
        if fits(full) || short >= 120 { return (size, edge, full) }
        // A small picture: the app's name alone, as large as fits, down to the smallest text (below it only when even that
        // does not fit; then it is cut).
        var shrunk = size
        while shrunk > 1 {
            let candidate = lines(spec.title, camera: nil, shrunk)
            if fits(candidate) { return (shrunk, edge, candidate) }
            let name = lines("BOKKI Filter", camera: nil, shrunk)
            if fits(name) { return (shrunk, edge, name) }
            if shrunk <= smallestText, ceil(name[0].1.lineHeight) <= room.height { return (shrunk, edge, name) }
            shrunk -= 0.5
        }
        return (1, edge, lines("BOKKI Filter", camera: nil, 1))
    }

    /// `image` with the mark laid on its bottom right corner, raised above `avoiding` (a date stamp's box) when they would
    /// touch. Every picture carries it; a small one gets smaller, shorter text (`layout`).
    static func apply(_ spec: Spec, to image: CIImage, avoiding: CGRect? = nil) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isEmpty else { return image }
        let (size, edge, lines) = layout(spec, in: extent)
        let widest = lines.map { ($0.0 as NSString).size(withAttributes: [.font: $0.1]).width }.max() ?? 0
        let maxWidth = max(extent.width - 2 * edge, 1)
        let width = min(widest.rounded(.up) + 2, maxWidth)
        let heights = lines.map { ceil($0.1.lineHeight) }
        let height = heights.reduce(0, +)
        let box = place(CGRect(x: extent.maxX - edge - width, y: extent.minY + edge, width: width, height: height),
                        avoiding: avoiding, gap: edge / 2, extent: extent)
        let color = backgroundColor(of: image, in: box.insetBy(dx: -size, dy: -size).intersection(extent))
        let tint = textColor(behind: color)
        let ink = UIColor(red: tint.r, green: tint.g, blue: tint.b, alpha: opacity)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let drawn = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            var top: CGFloat = 0
            let style = NSMutableParagraphStyle()
            style.alignment = .right
            style.lineBreakMode = .byTruncatingHead
            for (index, line) in lines.enumerated() {
                (line.0 as NSString).draw(in: CGRect(x: 0, y: top, width: width, height: heights[index]),
                                          withAttributes: [.font: line.1, .foregroundColor: ink, .paragraphStyle: style])
                top += heights[index]
            }
        }
        guard let cg = drawn.cgImage else { return image }
        let mark = CIImage(cgImage: cg).transformed(by: CGAffineTransform(translationX: box.minX, y: box.minY))
        return mark.composited(over: image).cropped(to: extent)
    }

    /// `box` moved up just above `avoiding` when the two would touch, staying inside `extent`.
    static func place(_ box: CGRect, avoiding: CGRect?, gap: CGFloat, extent: CGRect) -> CGRect {
        guard let avoiding, box.insetBy(dx: -gap, dy: -gap).intersects(avoiding) else { return box }
        var moved = box
        moved.origin.y = min(avoiding.maxY + gap, extent.maxY - box.height)
        return moved
    }

    /// The average colour of `region`, 0...1 in sRGB; mid grey when it cannot be read.
    static func backgroundColor(of image: CIImage, in region: CGRect) -> (r: Double, g: Double, b: Double) {
        guard !region.isEmpty else { return (0.5, 0.5, 0.5) }
        let average = image.cropped(to: region).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: region)])
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return (0.5, 0.5, 0.5) }
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: average.extent.minX, y: average.extent.minY, width: 1, height: 1),
                       format: .RGBA8, colorSpace: space)
        return (Double(pixel[0]) / 255, Double(pixel[1]) / 255, Double(pixel[2]) / 255)
    }
}
