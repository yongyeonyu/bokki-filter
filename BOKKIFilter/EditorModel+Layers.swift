import CoreGraphics
import Foundation
import SwiftUI

/// The layers of a photo in the light panel (대표 2026-11-26, like a layer app): the whole picture, and the two the Lasso
/// separates. Each has its own look and its own light effects; the whole picture's lie on both.
enum LightLayer: String, CaseIterable, Identifiable, Sendable {
    case whole, selected, background

    var id: String { rawValue }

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

    /// What the Selected layer covers (`CutoutStyle.coverage`), made again only when the part or its outline changes.
    func layerCoverage() -> CGImage? {
        guard let cutout = activeCutout else { return nil }
        let outline = cutout.style.outline
        let key = "\(cutout.feather),\(outline.style.rawValue),\(outline.width),\(outline.angle)"
        if let cache = layerCoverageCache, cache.mask === cutout.mask, cache.key == key { return cache.image }
        let image = cutout.style.coverage(cutout)
        layerCoverageCache = (cutout.mask, key, image)
        return image
    }

    /// The line between the two layers (`LayerEdge`), traced again only when what the Selected layer covers changes.
    func layerEdge() -> Path? {
        guard let coverage = layerCoverage() else { return nil }
        if let cache = layerEdgeCache, cache.coverage === coverage { return cache.path }
        let path = LayerEdge.path(of: coverage)
        layerEdgeCache = (coverage, path)
        return path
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
        if video != nil { light.blur = nil; return }
        guard let layer = shownLightLayer.effects else {
            let layers = light.layers
            light = .off
            light.layers = layers
            return
        }
        light.setLayer(layer, .off)
    }

    /// Nothing to reset on the shown layer.
    var shownLayerIsEmpty: Bool {
        if video != nil { return light.blur?.isEmpty ?? true }
        guard let layer = shownLightLayer.effects else { return light.effectsOnly.isEmpty && (light.blur?.isEmpty ?? true) && light.dateStamp == nil }
        return light.layer(layer).isEmpty
    }
}
