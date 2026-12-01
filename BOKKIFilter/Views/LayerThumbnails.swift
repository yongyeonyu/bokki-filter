import CameraLUTRender
import SwiftUI

/// The two layers as small previews on the picture, one above the other (대표 2026-11-26): what the Lasso selected, and the
/// background. Each shows only its own part, with its filter's flag small at the lower left. A tap picks the layer that the
/// look list, the strength slider and the light panel change; a tap on the picked one lets it go, back to the whole picture.
struct LayerThumbnails: View {
    let model: EditorModel
    /// The room there is for the two, under the close button.
    let height: CGFloat

    /// The whole picture has no preview of its own: it is what neither being picked means.
    nonisolated static let shown: [LightLayer] = [.selected, .background]

    var body: some View {
        let side = Self.side(for: height)
        VStack(spacing: Self.spacing) {
            ForEach(Self.shown) { layer in thumbnail(layer, side: side) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.layers")
    }

    static let spacing: CGFloat = 6

    /// 56 points, smaller when the picture is low (a phone on its side), never under the 44 points a finger needs.
    nonisolated static func side(for height: CGFloat) -> CGFloat { min(56, max(44, (height - 6) / 2)) }

    /// The layer shown after a preview is tapped.
    nonisolated static func tapped(_ layer: LightLayer, shown: LightLayer) -> LightLayer { layer == shown ? .whole : layer }

    private func thumbnail(_ layer: LightLayer, side: CGFloat) -> some View {
        let on = model.shownLightLayer == layer
        let look = Self.badgeLook(model.cutoutLook(layer == .selected ? .inside : .outside))
        let shape = RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous)
        return Button { model.lightLayer = Self.tapped(layer, shown: model.shownLightLayer) } label: {
            ZStack {
                LayerOnly.missing
                if let picture = model.graded ?? model.original {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .modifier(LayerOnly(layer: layer, coverage: model.layerCoverage()))
                }
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) { if let look { badge(look) } }
            .overlay(shape.stroke(on ? Style.rose : Color.white, lineWidth: on ? 3 : 1.5))
            .shadow(color: .black.opacity(0.3), radius: 3)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(layer.title) layer, \(look?.name ?? plainLook.name)")
        .accessibilityHint(on ? "Shows the whole picture again." : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.layer.\(layer.rawValue)")
    }

    /// The look a preview carries the mark of: the layer's own, and none for the untouched picture.
    nonisolated static func badgeLook(_ look: FilterLook?) -> FilterLook? {
        look?.id == plainLook.id ? nil : look
    }

    /// The filter's country flag (its kind's mark when it has none).
    private func badge(_ look: FilterLook) -> some View {
        Group {
            if let flag = UserLooks.flag(forLook: look.id) {
                Text(flag).font(.system(size: 13))
            } else {
                Image(systemName: LookKind.symbol(for: look)?.symbol ?? "camera.filters")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(Style.rose)
            }
        }
        .frame(width: 18, height: 18)
        .background(Color.white.opacity(0.9), in: Circle())
        .padding(2)
        .accessibilityHidden(true)
    }
}

/// A preview with only one layer of the picture: what the other has is left as flat grey. The whole picture, or no layers,
/// is the picture as it is.
struct LayerOnly: ViewModifier {
    let layer: LightLayer
    /// `EditorModel.layerCoverage`: white where the Selected layer is.
    let coverage: CGImage?

    static let missing = Color(white: 0.82)

    func body(content: Content) -> some View {
        if let part = layer.part, let coverage {
            content
                .mask {
                    let alpha = Image(decorative: coverage, scale: 1).resizable()
                    // The background is the other way round.
                    if part == .inside { alpha.luminanceToAlpha() } else { alpha.colorInvert().luminanceToAlpha() }
                }
                .background(Self.missing)
        } else {
            content
        }
    }
}
