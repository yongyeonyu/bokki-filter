import CameraLUTRender
import SwiftUI

/// The Filter tab of the light panel: the looks as small round pictures with their flags and names, and the shown layer's
/// strength under them. The whole picture's look is the picture's own (the one the strip of looks shows); a separated layer can
/// have another, at its own strength.
struct LayerLooks: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    private var looks: [FilterLook] { [plainLook] + model.looks.filter { $0.id != plainLook.id } }

    var body: some View {
        let layer = model.shownLightLayer
        let current = layer.part.map { model.cutoutLook($0)?.id } ?? model.selected
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(looks) { look in
                            let isOn = look.id == current
                            Button { choose(look, layer: layer) } label: {
                                VStack(spacing: 5) {
                                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    ZStack {
                                        Color(white: 0.90)
                                        if let image = model.thumbnails[look.id] ?? (look.id == plainLook.id ? model.original : nil) {
                                            Image(uiImage: image).resizable().scaledToFill()
                                        }
                                    }
                                    .frame(width: 52, height: 64)
                                    .clipShape(shape)
                                    .overlay(shape.strokeBorder(isOn ? Style.ink : Style.hairline, lineWidth: isOn ? 1.75 : 1))
                                    .modifier(LookBadges(look: look, tileWidth: 52))
                                    HStack(spacing: 2) {
                                        if let flag = UserLooks.flag(forLook: look.id) { Text(flag).font(PanelType.font(11, design: .default, typeSize)) }
                                        Text(look.name).font(PanelType.font(12, weight: isOn ? .semibold : .regular, typeSize))
                                            .foregroundStyle(isOn ? Style.ink : Style.faded).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    .frame(maxWidth: PanelType.column(80, typeSize))
                                }
                                .frame(width: PanelType.column(80, typeSize))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(look.id)
                            .accessibilityLabel(look.stationLabel)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityIdentifier("bokki.filter.light.look.\(look.id)")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 76 + PanelType.column(24, typeSize))
                .onAppear { reader.scrollTo(current, anchor: .center) }
                .onChange(of: layer) { reader.scrollTo(current, anchor: .center) }
                .onChange(of: current) { withAnimation { reader.scrollTo(current, anchor: .center) } }
            }
            strength(layer)
        }
    }

    private func choose(_ look: FilterLook, layer: LightLayer) {
        if let part = layer.part { model.setCutoutLook(part, to: look) } else { model.choose(look) }
    }

    /// The whole picture's strength is the picture's (1…10, like the slider under it); a layer's is its share of its own look.
    private func strength(_ layer: LightLayer) -> some View {
        let whole = layer.part == nil
        let range: ClosedRange<Double> = whole ? 1...10 : 0...1
        let value: Binding<Double> = switch layer.part {
        case nil: $model.strength
        case .inside?: Binding(get: { model.cutout?.inside ?? 1 }, set: { model.setInside($0) })
        case .outside?: Binding(get: { model.cutout?.outside ?? 1 }, set: { model.setOutside($0) })
        }
        return HStack(spacing: 8) {
            Text("Strength").font(PanelType.font(13, weight: .regular, typeSize)).foregroundStyle(Style.faded)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: PanelType.column(104, typeSize), alignment: .leading)
            Group {
                if whole { Slider(value: value, in: range, step: 1, onEditingChanged: { model.dragging = $0 }) }
                else { Slider(value: value, in: range, onEditingChanged: { model.dragging = $0 }) }
            }
            .tint(Style.rose)
            .accessibilityLabel("\(layer.title) strength")
            .accessibilityIdentifier("bokki.filter.light.look.strength")
            Text(verbatim: whole ? "\(Int(value.wrappedValue))" : String(format: "%.0f%%", value.wrappedValue * 100))
                .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
                .frame(width: PanelType.column(42, typeSize), alignment: .trailing)
        }
        .frame(minHeight: 28)
    }
}
