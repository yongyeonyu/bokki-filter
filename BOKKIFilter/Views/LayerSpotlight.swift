import SwiftUI
import Vision

/// The big picture with a layer picked (대표 2026-11-28): the other layer stays in sight, dimmed by half, with a thin dashed
/// line round it. The Background's line goes round the picture's own box too. For the eye only: what is saved is unchanged.
struct LayerSpotlight: ViewModifier {
    let layer: LightLayer
    /// `EditorModel.layerCoverage`: white where the Selected layer is.
    let coverage: CGImage?
    /// `EditorModel.layerEdge`: the line between the two layers.
    let edge: Path?

    static let dim = 0.5

    /// The box goes round the Background when it is the dimmed one, that is while the Selected layer is picked.
    nonisolated static func boxesPicture(picked: LightLayer) -> Bool { picked == .selected }

    func body(content: Content) -> some View {
        if let part = layer.part, let coverage {
            content.overlay {
                ZStack {
                    Color.black.opacity(Self.dim)
                        .mask {
                            let alpha = Image(decorative: coverage, scale: 1).resizable()
                            // What is not picked: with the Selected layer picked, the background, the other way round.
                            if part == .inside { alpha.colorInvert().luminanceToAlpha() } else { alpha.luminanceToAlpha() }
                        }
                    GeometryReader { proxy in
                        let size = proxy.size
                        var line = (edge ?? Path()).applying(CGAffineTransform(scaleX: size.width, y: size.height))
                        if Self.boxesPicture(picked: layer) {
                            line.addRect(CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5))
                        }
                        return ZStack {
                            // Dark under white, so the line reads on a bright sky as on a night street.
                            line.stroke(.black.opacity(0.45), style: Self.stroke(3))
                            line.stroke(.white, style: Self.stroke(1.5))
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        } else {
            content
        }
    }

    private static func stroke(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round, dash: [6, 4])
    }
}

/// The line round the white of a grey mask, as a path in 0…1 of the picture, top left first.
enum LayerEdge {
    private static let side = 768
    /// Shares of the long side: how far the line may leave the traced edge, and the smallest piece that gets a line.
    private static let tolerance = 0.002
    private static let speck: CGFloat = 0.02

    static func path(of mask: CGImage) -> Path {
        let request = VNDetectContoursRequest()
        request.detectsDarkOnLight = false
        request.contrastAdjustment = 1
        request.maximumImageDimension = side
        guard (try? VNImageRequestHandler(cgImage: mask).perform([request])) != nil, let found = request.results?.first else { return Path() }
        let long = CGFloat(max(mask.width, mask.height, 1))
        let size = CGSize(width: CGFloat(mask.width) / long, height: CGFloat(mask.height) / long)
        var path = Path()
        // Every ring, holes inside holes too.
        var waiting = found.topLevelContours
        while let contour = waiting.popLast() {
            waiting.append(contentsOf: contour.childContours)
            // Vision counts from the bottom. Measured in shares of the long side, so the tolerance is the same both ways.
            let points = contour.normalizedPoints.map { CGPoint(x: CGFloat($0.x) * size.width, y: (1 - CGFloat($0.y)) * size.height) }
            let xs = points.map(\.x), ys = points.map(\.y)
            guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max(),
                  max(right - left, bottom - top) >= speck else { continue }
            let line = CutoutStyle.simplified(points, tolerance: tolerance)
            guard line.count >= 3 else { continue }
            path.addLines(line.map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) })
            path.closeSubpath()
        }
        return path
    }
}
