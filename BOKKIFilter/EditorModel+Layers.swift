import CoreGraphics
import Foundation
import SwiftUI

/// The layers of a photo in the light panel (대표 2026-11-26, like a layer app): the whole picture, and the two the Lasso
/// separates. Each has its own look and its own light effects; the whole picture's lie on both.
enum LightLayer: String, CaseIterable, Identifiable, Sendable {
    case whole, selected, background

    var id: String { rawValue }

    var editingLabel: String? {
        switch self {
        case .whole: nil
        case .selected: "Editing selection"
        case .background: "Editing background"
        }
    }

    var title: String {
        switch self {
        case .whole: "Whole"
        case .selected: "Selected"
        case .background: "Background"
        }
    }

    /// Where its own effects are kept; nil for the whole picture.
    var effects: LightEffects.Layer? {
        switch self {
        case .whole: nil
        case .selected: .chosen
        case .background: .rest
        }
    }

    /// Which part of the cut-out it is; nil for the whole picture.
    var part: EditorModel.CutoutPart? {
        switch self {
        case .whole: nil
        case .selected: .inside
        case .background: .outside
        }
    }
}

extension EditorModel {
    /// The layer the panel shows: a separated one only while a part is chosen on a photo.
    var shownLightLayer: LightLayer { Self.shownLayer(lightLayer, hasPart: activeCutout != nil && video == nil) }

    nonisolated static func shownLayer(_ wanted: LightLayer, hasPart: Bool) -> LightLayer { hasPart ? wanted : .whole }

    /// What to hand a view that asks for a layer drawing (the coverage, or the line round it).
    enum LayerDrawing: Equatable {
        /// The kept one still fits.
        case kept
        /// The kept one, although the part has changed since: it is made again when the finger lifts.
        case last
        /// Nothing is kept and a finger is down: whatever costs nothing.
        case standIn
        /// Make it now, and keep it.
        case make
    }

    /// Making one runs on the main actor from a view's body (with an outline, a trace of its edges), so never while a finger
    /// paints or drags a slider.
    nonisolated static func layerDrawing(fits: Bool, hasLast: Bool, fingerDown: Bool) -> LayerDrawing {
        if fits { return .kept }
        guard fingerDown else { return .make }
        return hasLast ? .last : .standIn
    }

    /// `dragging` is read first and every time: it is observed, so the views that asked are drawn again when the finger lifts.
    private var fingerIsDown: Bool { dragging || cutoutStroking }

    /// What the Selected layer covers (`CutoutStyle.coverage`), made again only when the part or its outline changes. While
    /// the finger is down: the last one, or the mask as it is.
    func layerCoverage() -> CGImage? {
        guard let cutout = activeCutout else { return nil }
        let outline = cutout.style.outline
        let key = "\(cutout.feather),\(outline.style.rawValue),\(outline.width),\(outline.angle)"
        let cache = layerCoverageCache
        let fits = cache.map { $0.mask === cutout.mask && $0.key == key } ?? false
        switch Self.layerDrawing(fits: fits, hasLast: cache != nil, fingerDown: fingerIsDown) {
        case .kept, .last: return cache?.image
        case .standIn: return cutout.mask
        case .make:
            let image = cutout.style.coverage(cutout)
            layerCoverageCache = (cutout.mask, key, image)
            return image
        }
    }

    /// The line between the two layers (`LayerEdge`), traced again only when what the Selected layer covers changes. While
    /// the finger is down: the last one, or none.
    func layerEdge() -> Path? {
        guard let coverage = layerCoverage() else { return nil }
        let cache = layerEdgeCache
        let fits = cache.map { $0.coverage === coverage } ?? false
        switch Self.layerDrawing(fits: fits, hasLast: cache != nil, fingerDown: fingerIsDown) {
        case .kept, .last: return cache?.path
        case .standIn: return nil
        case .make:
            let path = LayerEdge.path(of: coverage)
            layerEdgeCache = (coverage, path)
            return path
        }
    }

    /// The effects of the shown layer, for the panel to read and change: the whole picture's (with its blur and date stamp),
    /// or a separated layer's own.
    var layerLight: LightEffects {
        get {
            guard let layer = shownLightLayer.effects else { return light }
            return light.layer(layer)
        }
        set {
            guard let layer = shownLightLayer.effects else { light = newValue; return }
            light.setLayer(layer, newValue)
        }
    }

    /// Reset in the panel: the shown layer's effects. The whole picture keeps the layers' own.
    func resetShownLayer() {
        if video != nil { light.blur = nil; light.movie = nil; return }
        guard let layer = shownLightLayer.effects else {
            let layers = light.layers, picture = light.picture
            light = .off
            light.layers = layers
            // The framing and the adjustments have their own panel and Reset.
            light.picture = picture
            return
        }
        light.setLayer(layer, .off)
    }

    /// Nothing to reset on the shown layer.
    var shownLayerIsEmpty: Bool {
        if video != nil { return (light.blur?.isEmpty ?? true) && (light.movie?.isEmpty ?? true) }
        guard let layer = shownLightLayer.effects else { return light.effectsOnly.isEmpty && (light.blur?.isEmpty ?? true) && light.dateStamp == nil }
        return light.layer(layer).isEmpty
    }
}
