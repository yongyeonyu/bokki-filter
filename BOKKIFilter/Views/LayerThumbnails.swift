import CameraLUTRender
import SwiftUI

/// The two layers as small previews on the picture, one above the other (대표 2026-11-26): what the Lasso selected, and the
/// background. Each shows only its own part, with its filter's flag small at the lower left. A tap picks the layer that the
/// look list, the strength slider and the light panel change; a tap on the picked one lets it go, back to the whole picture.
struct LayerThumbnails: View {
    let model: EditorModel
    /// The room there is for the two on the picture (the light panel open).
    var height: CGFloat = 0
    /// In the tool row, right of the light button (대표 2026-12-01): side by side and this small, off the picture.
    var rowSide: CGFloat? = nil

    /// The whole picture has no preview of its own: it is what neither being picked means.
    nonisolated static let shown: [LightLayer] = [.selected, .background]

    var body: some View {
        let side = rowSide ?? Self.side(for: height)
        let layout = rowSide == nil ? AnyLayout(VStackLayout(spacing: Self.spacing)) : AnyLayout(HStackLayout(spacing: Self.spacing))
        layout {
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
            .overlay(alignment: .bottomLeading) { if let look { badge(look, small: rowSide != nil) } }
            .overlay {
                if on {
                    shape.strokeBorder(.white, lineWidth: 2)
                    shape.stroke(Style.rose, lineWidth: 3)
                } else {
                    shape.stroke(rowSide == nil ? Color.white : Style.ink.opacity(0.2), lineWidth: 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: rowSide == nil ? 11 : 8, weight: .black))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Style.rose, in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .offset(x: 3, y: -3)
                        .accessibilityHidden(true)
                }
            }
            .shadow(color: .black.opacity(rowSide == nil ? 0.3 : 0), radius: 3)
            // A small one in the row still takes a finger: 44 points round it.
            .contentShape(MinimumHitShape())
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
    private func badge(_ look: FilterLook, small: Bool = false) -> some View {
        let k: CGFloat = small ? 0.65 : 1
        return Group {
            if let flag = UserLooks.flag(forLook: look.id) {
                Text(flag).font(.system(size: 13 * k))
            } else {
                Image(systemName: LookKind.symbol(for: look)?.symbol ?? "camera.filters")
                    .font(.system(size: 9 * k, weight: .bold)).foregroundStyle(Style.rose)
            }
        }
        .frame(width: 18 * k, height: 18 * k)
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
