import SwiftUI

/// Crop and Adjust (2026-12-01, after Apple Photos, Lightroom, VSCO and Snapseed): the panel takes the place of the graphs and
/// the looks under the picture, as the Light panel does, so the picture stays where it is. One low line: Reset (the shown tab
/// only), the two tabs, Done. Crop: the ratio chips, a quarter turn, a mirror and the straightening; the box itself is on the
/// picture (`CropOverlay`). Adjust: Auto first, then one icon per adjustment (a ring shows how far it is moved) and one slider
/// for the chosen one; a double tap on the slider puts it back to 0. Photos and movies alike.
struct PicturePanel: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 6) {
            Rectangle()
                .fill(Style.hairline)
                .frame(height: 1)
                .padding(.horizontal, 20)
            HStack(spacing: 10) {
                Button("Reset") { model.resetPictureTab() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(model.pictureTabIsEmpty ? Style.faded.opacity(0.45) : Style.faded)
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .disabled(model.pictureTabIsEmpty)
                    .accessibilityIdentifier("bokki.filter.picture.reset")
                Picker("Tool", selection: $model.pictureTab) {
                    ForEach(PicturePanelTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityIdentifier("bokki.filter.picture.tab")
                Button { model.closePicture() } label: {
                    Text("Done")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Style.ink))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("bokki.filter.picture.done")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.ink)
            .padding(.horizontal, 20)
            ScrollView {
                Group {
                    switch model.pictureTab {
                    case .crop: CropControls(model: model)
                    case .adjust: AdjustControls(model: model)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, 4)
        .onDisappear { model.dragging = false; model.croppingNow = false }
    }
}

// MARK: - Crop

private struct CropControls: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let geometry = model.picture.geometry
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(CropRatio.allCases, id: \.self) { ratio in
                        let on = geometry.ratio == ratio
                        Button { model.chooseRatio(ratio) } label: {
                            Text(ratio.title)
                                .font(PanelType.font(13.5, weight: on ? .semibold : .medium, typeSize))
                                .foregroundStyle(on ? .white : Style.ink)
                                .padding(.horizontal, 13)
                                .frame(minHeight: 30)
                                .background(Capsule().fill(on ? Style.ink : Color.white))
                                .overlay(Capsule().strokeBorder(on ? Color.clear : Style.hairline, lineWidth: 1))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("bokki.filter.crop.ratio.\(ratio.rawValue)")
                    }
                }
            }
            HStack(spacing: 4) {
                Button { model.turnPicture() } label: {
                    Image(systemName: "rotate.right")
                        .font(.system(size: 18))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Rotate 90 degrees")
                .accessibilityIdentifier("bokki.filter.crop.rotate")
                Button { model.mirrorPicture() } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                        .font(.system(size: 18))
                        .foregroundStyle(geometry.mirrored ? Style.rose : Style.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Flip")
                .accessibilityAddTraits(geometry.mirrored ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.crop.flip")
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Straighten").font(PanelType.font(14, typeSize)).foregroundStyle(Style.ink)
                        Spacer()
                        Text(verbatim: Self.degrees(geometry.angle)).font(PanelType.mono(13, typeSize)).foregroundStyle(Style.faded)
                    }
                    Slider(value: Binding(get: { geometry.angle }, set: { model.straighten($0) }),
                           in: PictureGeometry.angleRange) { editing in model.dragging = editing }
                        .tint(Style.rose)
                        .simultaneousGesture(TapGesture(count: 2).onEnded { model.straighten(0) })
                        .accessibilityLabel("Straighten")
                        .accessibilityValue(Self.degrees(geometry.angle))
                        .accessibilityIdentifier("bokki.filter.crop.straighten")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.ink)
            Text("Drag the corners or the box on the picture. Double-tap a slider to set it back.")
                .font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
        }
    }

    static func degrees(_ angle: Double) -> String { String(format: "%.1f°", angle) }
}

// MARK: - Adjust

private struct AdjustControls: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var autoRunning = false

    var body: some View {
        let adjust = model.picture.adjust
        let slider = model.adjustSlider
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button {
                            autoRunning = true
                            Task { await model.autoAdjust(); autoRunning = false }
                        } label: {
                            icon("wand.and.stars", title: "Auto", fill: 0, chosen: false, busy: autoRunning)
                        }
                        .disabled(autoRunning)
                        .accessibilityLabel("Auto")
                        .accessibilityHint("Sets exposure, white balance and contrast for this picture")
                        .accessibilityIdentifier("bokki.filter.adjust.auto")
                        ForEach(PictureAdjust.Slider.allCases, id: \.self) { s in
                            Button { model.adjustSlider = s } label: {
                                icon(s.symbol, title: s.title, fill: abs(adjust[s]), chosen: s == slider)
                            }
                            .id(s)
                            .accessibilityLabel(s.title)
                            .accessibilityValue(adjust[s] == 0 ? "Not changed" : "\(PictureAdjust.shown(adjust[s]))")
                            .accessibilityAddTraits(s == slider ? .isSelected : [])
                            .accessibilityIdentifier("bokki.filter.adjust.\(s.rawValue)")
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onAppear { proxy.scrollTo(slider, anchor: .center) }
                .onChange(of: model.adjustSlider) { _, next in
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(next, anchor: .center) }
                }
            }
            HStack {
                Text(slider.title).font(PanelType.font(15, weight: .semibold, typeSize)).foregroundStyle(Style.ink)
                Spacer()
                Text(verbatim: "\(PictureAdjust.shown(adjust[slider]))").font(PanelType.mono(14, typeSize)).foregroundStyle(Style.faded)
            }
            Slider(value: Binding(get: { adjust[slider] }, set: { model.setAdjust(slider, $0) }), in: slider.range) { editing in
                model.dragging = editing
            }
            .tint(Style.rose)
            .simultaneousGesture(TapGesture(count: 2).onEnded { model.setAdjust(slider, 0) })
            .accessibilityLabel(slider.title)
            .accessibilityValue("\(PictureAdjust.shown(adjust[slider]))")
            .accessibilityIdentifier("bokki.filter.adjust.slider")
        }
    }

    /// One adjustment: its symbol in a circle whose ring fills as far as it is moved, and its name under it.
    private func icon(_ symbol: String, title: String, fill: Double, chosen: Bool, busy: Bool = false) -> some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Style.track, lineWidth: 2)
                Circle().trim(from: 0, to: fill).stroke(Style.rose, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if busy {
                    ProgressView().controlSize(.small).tint(Style.rose)
                } else {
                    Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(chosen ? Style.rose : Style.ink)
                }
            }
            .frame(width: 40, height: 40)
            .background(Circle().fill(chosen ? Style.rose.opacity(0.14) : .clear))
            Text(title).font(PanelType.font(10, typeSize)).foregroundStyle(chosen ? Style.ink : Style.faded).lineLimit(1)
        }
        .frame(minWidth: 52, minHeight: 58)
        .contentShape(Rectangle())
    }
}

// MARK: - Tool buttons

/// The Crop and Adjust buttons in the tool row under the look's name. In use: rose. Without PRO: dimmed, a tap says why.
struct PictureToolButtons: View {
    let model: EditorModel
    let width: CGFloat
    let locked: Bool

    var body: some View {
        Button { model.openPicture(.crop) } label: {
            Image(systemName: "crop.rotate")
                .font(.system(size: 17))
                .foregroundStyle(model.framingIsSet ? Style.rose : Style.ink)
                .frame(minWidth: width, minHeight: 28)
                .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .opacity(locked ? 0.35 : 1)
        .accessibilityLabel("Crop and rotate")
        .accessibilityHint(locked ? "Part of PRO" : "")
        .accessibilityIdentifier("bokki.filter.crop")
        Button { model.openPicture(.adjust) } label: {
            Image(systemName: "dial.low")
                .font(.system(size: 17))
                .foregroundStyle(model.adjustIsSet ? Style.rose : Style.ink)
                .frame(minWidth: width, minHeight: 28)
                .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .opacity(locked ? 0.35 : 1)
        .accessibilityLabel("Adjust")
        .accessibilityHint(locked ? "Part of PRO" : "")
        .accessibilityIdentifier("bokki.filter.adjust")
    }
}
