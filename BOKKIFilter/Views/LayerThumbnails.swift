import CameraLUTRender
import SwiftUI

/// The layers as small previews on the picture, one above the other (대표 2026-11-26): the whole picture, what the Lasso
/// selected, and the background. Each shows only its own part, with its filter's flag small at the lower left. A tap picks the
/// layer that the look list, the strength slider and the light panel change.
struct LayerThumbnails: View {
    let model: EditorModel
    /// The room there is for the three, under the close button.
    let height: CGFloat

    var body: some View {
        let side = Self.side(for: height)
        VStack(spacing: Self.spacing) {
            ForEach(LightLayer.allCases) { layer in thumbnail(layer, side: side) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.layers")
    }

    static let spacing: CGFloat = 6

    /// 56 points, smaller when the picture is low (a phone on its side), never under the 44 points a finger needs.
    nonisolated static func side(for height: CGFloat) -> CGFloat { min(56, max(44, (height - 2 * 6) / 3)) }

    private func thumbnail(_ layer: LightLayer, side: CGFloat) -> some View {
        let on = model.shownLightLayer == layer
        let look = layer.part.map { model.cutoutLook($0) } ?? model.selectedLook
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { model.lightLayer = layer } label: {
            ZStack {
                // What the layer does not have shows as grey.
                Color(white: 0.82)
                if let picture = model.graded ?? model.original {
                    layerPicture(picture, layer: layer, side: side)
                }
            }
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) { badge(look) }
            .overlay(shape.stroke(on ? Style.rose : Color.white, lineWidth: on ? 3 : 1.5))
            .shadow(color: .black.opacity(0.3), radius: 3)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(layer.title) layer, \(look?.name ?? "")")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.layer.\(layer.rawValue)")
    }

    @ViewBuilder
    private func layerPicture(_ picture: UIImage, layer: LightLayer, side: CGFloat) -> some View {
        let image = Image(uiImage: picture).resizable().scaledToFit()
        if let part = layer.part, let mask = model.activeCutout?.mask {
            // The mask is white on the selected part; the background is the other way round.
            image.mask {
                let alpha = Image(decorative: mask, scale: 1).resizable()
                if part == .inside { alpha.luminanceToAlpha() } else { alpha.colorInvert().luminanceToAlpha() }
            }
            .frame(width: side, height: side)
        } else {
            image.frame(width: side, height: side)
        }
    }

    /// The filter's country flag, or its kind's mark when it has none; nothing for the untouched picture.
    @ViewBuilder
    private func badge(_ look: FilterLook?) -> some View {
        if let look, look.id != plainLook.id {
            Group {
                if let flag = CameraLUTPresets.flag(forIdentifier: look.id) {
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
}
