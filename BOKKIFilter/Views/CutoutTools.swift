import SwiftUI

/// The tools that separate a photo into layers in the cut-out sheet: which tool is in hand, the brush's size, and what a finger
/// on the picture is doing. The part they choose is `EditorModel.cutout`.
@MainActor @Observable final class CutoutDesk {
    enum Tool: String, CaseIterable { case pick = "Pick", lasso = "Lasso", colour = "Colour", brush = "Brush", erase = "Erase" }
    var tool = Tool.pick
    /// Pick: a tap takes the thing away instead of adding it.
    var pickRemoves = false
    /// Lasso: the drawn loop takes its part away instead of adding it (대표 2026-12-01).
    var lassoRemoves = false
    var brush = 0.04
    /// The Brush size slider is held: the circle is shown in the middle of the picture.
    var sizingBrush = false
    /// Brush or Erase is waiting for a tap on the photo to take its colour.
    var pickingColour = false
    var working = false
    /// Blend width is being dragged: the picture is drawn smaller so it keeps up.
    var adjusting = false
    /// The lasso's line and the brush's place while a finger moves.
    let trace = StrokeTrace()
    @ObservationIgnored private var last: CGPoint?

    var showsBrush: Bool { tool == .brush || tool == .erase }

    /// A tap on the picture, at `at` (0...1 across it).
    func tap(at: CGPoint, model: EditorModel) {
        guard !working else { return }
        switch tool {
        case .pick: Task { working = true; await model.selectSubject(at: at); working = false }
        case .colour: Task { working = true; await model.selectColour(at: at); working = false }
        case .brush, .erase:
            guard pickingColour else { return }
            Task { working = true; await model.pickCutoutColour(at: at); pickingColour = false; working = false }
        case .lasso: return
        }
    }

    /// One finger moving: the lasso's line, or the brush. `zoom` is how far the picture is enlarged; the brush keeps its size on
    /// screen, so zooming in paints finer.
    func draw(_ phase: CutoutTouchSurface.Phase, _ point: CGPoint, zoom: CGFloat = 1, model: EditorModel) {
        guard !working else { return }
        switch tool {
        case .pick, .colour: return
        case .lasso:
            switch phase {
            case .began: trace.loop = [point]
            case .changed: trace.loop.append(point)
            case .ended:
                let drawn = trace.loop + [point]
                trace.loop = []
                Task { working = true; await model.selectInLoop(drawn); working = false }
            case .cancelled: trace.loop = []
            }
        case .brush, .erase:
            guard !pickingColour else { return }
            switch phase {
            case .began:
                model.beginCutoutStroke()
                last = nil
                fallthrough
            case .changed:
                model.paintCutout(from: last ?? point, to: point, radius: brush / Double(max(zoom, 1)), erase: tool == .erase)
                last = point
                trace.brushAt = point
            case .ended:
                last = nil
                trace.brushAt = nil
                model.endCutoutStroke()
            case .cancelled:
                last = nil
                trace.brushAt = nil
                model.cancelCutoutStroke()
            }
        }
    }

    /// The circle the brush paints, in screen points: `brush` is a share of the picture's short side as it fits the screen.
    nonisolated static func brushDiameter(_ brush: Double, fitted: CGRect) -> Double {
        2 * brush * Double(min(fitted.width, fitted.height))
    }
}

/// The switches of the cut-out sheet, under the photo and over the sliders (대표 2026-11-27): the tool row (Pick, Lasso, Colour, Brush, Erase), and
/// under it the chosen tool's own switch with Clear, Undo and Redo, all drawn as the same white capsules. `id` is the start of
/// the accessibility identifiers (`bokki.filter.cutout`).
struct CutoutToolSwitches: View {
    @Bindable var model: EditorModel
    let id: String
    /// Subject and Done, either side of the tools on one line (the light panel's Reset and Done).
    var onSubject: (() -> Void)? = nil
    var onDone: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var desk = model.cutoutDesk
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                if let onSubject {
                    Button("Subject", action: onSubject)
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .disabled(desk.working)
                        .accessibilityIdentifier("\(id).subject")
                }
                Picker("Tool", selection: $desk.tool) {
                    ForEach(CutoutDesk.Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                // Five tool names share the phone's width: they stay at the default size, as the light panel's do.
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityIdentifier("\(id).tool")
                if let onDone {
                    Button("Done", action: onDone)
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("\(id).done")
                }
            }
            // The light panel's header line: the same size, colour and plain buttons.
            .font(.system(size: 15, design: .rounded))
            .buttonStyle(.plain)
            .foregroundStyle(Style.rose)
            // One row whatever the tool, so the photo never moves.
            HStack(spacing: 8) {
                switch desk.tool {
                case .pick:
                    pickModeMenu
                case .lasso:
                    lassoModeButtons
                    magnetic
                case .colour:
                    swatch
                    if model.cutoutColour == nil {
                        Text("Tap a colour in the photo.").font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                case .brush, .erase:
                    brushColourMenu
                }
                Spacer(minLength: 0)
                editBar
            }
            // One height for every tool, grown a little with the text size.
            .frame(height: PanelType.column(44, typeSize))
        }
        .tint(Style.rose)
    }

    /// What a tap with Pick does: the thing joins the choice, or leaves it. Two buttons side by side, the chosen one filled
    /// (2026-12-01, was a menu).
    private var pickModeMenu: some View {
        let desk = model.cutoutDesk
        return modePair(removes: desk.pickRemoves, name: "pick") { desk.pickRemoves = $0 }
    }

    /// Lasso's Add and Remove, the same two buttons as Pick's (대표 2026-12-01).
    private var lassoModeButtons: some View {
        let desk = model.cutoutDesk
        return modePair(removes: desk.lassoRemoves, name: "lasso") { desk.lassoRemoves = $0 }
    }

    /// Add and Remove as two buttons; on a narrow phone they shrink to + and − so the row never runs over.
    private func modePair(removes: Bool, name: String, set: @escaping (Bool) -> Void) -> some View {
        func pair(words: Bool) -> some View {
            HStack(spacing: 6) {
                Button { set(false) } label: {
                    chip(on: !removes, round: !words) { if words { Label("Add", systemImage: "plus") } else { Image(systemName: "plus") } }
                }
                .accessibilityLabel("Add")
                .accessibilityAddTraits(!removes ? .isSelected : [])
                .accessibilityIdentifier("\(id).\(name)-add")
                Button { set(true) } label: {
                    chip(on: removes, round: !words) { if words { Label("Remove", systemImage: "minus") } else { Image(systemName: "minus") } }
                }
                .accessibilityLabel("Remove")
                .accessibilityAddTraits(removes ? .isSelected : [])
                .accessibilityIdentifier("\(id).\(name)-remove")
            }
            .buttonStyle(.plain)
        }
        return ViewThatFits(in: .horizontal) {
            pair(words: true)
            pair(words: false)
        }
    }

    private var magnetic: some View {
        let on = model.magneticLasso
        return Button { model.magneticLasso.toggle() } label: {
            ViewThatFits(in: .horizontal) {
                chip(on: on) { Label("Magnetic", systemImage: on ? "checkmark" : "circle") }
                chip(on: on, round: true) { Image(systemName: "magnet") }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Magnetic")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("\(id).magnetic")
    }

    private var editBar: some View {
        ViewThatFits(in: .horizontal) {
            editButtons(clearWord: true)
            editButtons(clearWord: false)
        }
    }

    private func editButtons(clearWord: Bool) -> some View {
        HStack(spacing: 6) {
            editButton("xmark", title: clearWord ? "Clear" : nil, label: "Clear", name: "clear", enabled: model.cutoutHasPixels) { model.clearCutout() }
            editButton("arrow.uturn.backward", label: "Undo", name: "undo", enabled: model.cutoutHistory.canUndo) { model.undoCutout() }
            editButton("arrow.uturn.forward", label: "Redo", name: "redo", enabled: model.cutoutHistory.canRedo) { model.redoCutout() }
        }
        .buttonStyle(.plain)
        // The round chips sit in 44-point tap areas; the last one's spare 4 points hang past the edge so Redo's circle
        // lines up with the picture's right edge (2026-12-01).
        .padding(.trailing, -4)
    }

    private func editButton(_ symbol: String, title: String? = nil, label: String? = nil, name: String, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        let working = model.cutoutDesk.working
        return Button(action: action) {
            chip(round: title == nil) {
                Group {
                    if let title { Label(title, systemImage: symbol) } else { Image(systemName: symbol) }
                }
                // Only the mark fades: the capsule stays, so a button that cannot be used yet is still seen in its place.
                .opacity(enabled && !working ? 1 : 0.35)
            }
        }
        .disabled(!enabled || working)
        .accessibilityLabel(title ?? label ?? "")
        .accessibilityIdentifier("\(id).\(name)")
    }

    /// The one shape of every switch here: a white capsule with a rose edge (a circle when it holds only a mark), filled rose
    /// while it is on. Drawn 36 points high in a 44-point tap area.
    private func chip<Content: View>(on: Bool = false, round: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        content()
            .labelStyle(ChipLabelStyle())
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .lineLimit(1)
            // A switch's word is never cut short; the hint beside it gives way instead.
            .fixedSize()
            .foregroundStyle(on ? Color.white : Style.rose)
            .padding(.horizontal, round ? 0 : 12)
            .frame(minWidth: 36, minHeight: 36, maxHeight: 36)
            .background(on ? Style.rose : Color.white.opacity(0.85), in: Capsule())
            .overlay(Capsule().stroke(Style.rose.opacity(0.35), lineWidth: 1))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// The picked colour as a small round swatch (dashed when there is none yet).
    private var swatch: some View {
        Group {
            if let colour = model.cutoutColour {
                let c = ColourRange.rgb(colour)
                Circle().fill(Color(red: c.r, green: c.g, blue: c.b)).overlay(Circle().stroke(Color.white, lineWidth: 2))
            } else {
                Circle().stroke(Style.rose.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: .black.opacity(0.2), radius: 1)
        .accessibilityHidden(true)
    }

    /// Brush and Erase on any colour, or only on the picked one; "Pick a colour" waits for a tap on the photo.
    private var brushColourMenu: some View {
        let desk = model.cutoutDesk
        let picked = model.brushColourOnly && model.cutoutColour != nil
        let name = desk.pickingColour ? "Tap the photo" : picked ? "Picked colour" : "Any colour"
        return Menu {
            Button { model.brushColourOnly = false; desk.pickingColour = false } label: {
                if model.brushColourOnly { Text("Any colour") } else { Label("Any colour", systemImage: "checkmark") }
            }
            Button { model.brushColourOnly = true; desk.pickingColour = false } label: {
                if model.brushColourOnly { Label("Picked colour", systemImage: "checkmark") } else { Text("Picked colour") }
            }
            .disabled(model.cutoutColour == nil)
            Button { desk.pickingColour = true } label: { Label("Pick a colour from the photo", systemImage: "eyedropper") }
        } label: {
            chip {
                HStack(spacing: 6) {
                    if desk.pickingColour { Image(systemName: "eyedropper") } else if picked { swatch }
                    Text(name)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
                }
            }
        }
        .accessibilityLabel("Brush colour")
        .accessibilityValue(picked ? "Picked colour" : "Any colour")
        .accessibilityIdentifier("\(id).brush-colour")
    }
}

/// The mark close to its word, as the switches draw it.
private struct ChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}

/// The sliders of the cut-out sheet, under the switches: the chosen tool's own, and Blend width. Always two rows of one height;
/// a slider with nothing to work on yet stays in its place, dimmed.
struct CutoutToolSliders: View {
    @Bindable var model: EditorModel
    let id: String
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A slider's share of its range, or "Off" at the left end of one that switches off there.
    nonisolated static func valueText(_ value: Double, in range: ClosedRange<Double>, offAtStart: Bool) -> String {
        if offAtStart, value <= range.lowerBound { return "Off" }
        return String(format: "%.0f%%", (value - range.lowerBound) / (range.upperBound - range.lowerBound) * 100)
    }

    /// One height for both rows, grown a little with the text size.
    private var rowHeight: CGFloat { PanelType.column(40, typeSize) }

    var body: some View {
        @Bindable var desk = model.cutoutDesk
        VStack(spacing: 4) {
            Group {
                switch desk.tool {
                case .pick:
                    slider("Sensitivity", value: Binding(get: { model.pickSensitivity }, set: { model.pickSensitivity = $0 }),
                           range: 0...1, name: "sensitivity", step: 0.5)
                case .lasso:
                    slider("Sensitivity", value: $model.lassoSensitivity, range: 0...1, name: "lasso-sensitivity")
                        .disabled(!model.magneticLasso)
                        .opacity(model.magneticLasso ? 1 : 0.4)
                case .colour:
                    slider("Range", value: $model.colourRange, range: 0...1, name: "colour-range",
                           editing: { if !$0 { model.redoColourRange() } })
                        .disabled(model.cutoutColour == nil)
                        .opacity(model.cutoutColour == nil ? 0.4 : 1)
                case .brush, .erase:
                    let ranged = !desk.pickingColour && model.brushColourOnly && model.cutoutColour != nil
                    // Two sliders share the row once the brush keeps to a colour: short names and no shares.
                    HStack(spacing: 12) {
                        slider("Brush", compact: ranged ? "Size" : nil, value: $desk.brush, range: 0.01...0.12, name: "brush",
                               editing: { desk.sizingBrush = $0 })
                        if ranged {
                            slider("Range", compact: "Range", value: $model.colourRange, range: 0...1, name: "brush-colour-range")
                        }
                    }
                }
            }
            .frame(height: rowHeight)
            slider("Blend width", adjusts: true, offAtStart: true,
                   value: Binding(get: { model.cutout?.feather ?? 0 }, set: { model.setBlend(Cutout.snappedFeather($0)) }),
                   range: Cutout.featherRange, name: "blend")
                .frame(height: rowHeight)
        }
        .tint(Style.rose)
    }

    /// A slider with its name before it, in a column of one width so the tracks line up, and its share after it. `compact`
    /// is for half a row: that name at its own width, and no share.
    /// `offAtStart`: the left end switches it off, and says so.
    private func slider(_ title: String, compact: String? = nil, adjusts: Bool = false, offAtStart: Bool = false, value: Binding<Double>,
                        range: ClosedRange<Double>, name: String, step: Double? = nil, editing: ((Bool) -> Void)? = nil) -> some View {
        let desk = model.cutoutDesk
        return HStack(spacing: 8) {
            Group {
                if let compact { Text(compact).fixedSize() }
                else { Text(title).lineLimit(1).minimumScaleFactor(0.7).frame(width: PanelType.column(84, typeSize), alignment: .leading) }
            }
            // The panel's text follows the text size up to a cap, like the light and cut-out style panels.
            .font(PanelType.font(13, typeSize))
            Group {
                if let step { Slider(value: value, in: range, step: step, onEditingChanged: { if adjusts { desk.adjusting = $0 }; editing?($0) }) }
                else { Slider(value: value, in: range, onEditingChanged: { if adjusts { desk.adjusting = $0 }; editing?($0) }) }
            }
            .accessibilityLabel(title).accessibilityIdentifier("\(id).\(name)")
            .accessibilityValue(Text(verbatim: Self.valueText(value.wrappedValue, in: range, offAtStart: offAtStart)))
            if compact == nil {
                Text(verbatim: Self.valueText(value.wrappedValue, in: range, offAtStart: offAtStart))
                    .font(PanelType.mono(12, typeSize)).frame(width: PanelType.column(36, typeSize), alignment: .trailing)
            }
        }
    }
}

/// The chosen part over a picture drawn at `rect`: in red, as soft at its edge as Blend width makes the join, with that join
/// as a white band; the lasso's line and the brush's circle. `fitted` is where the picture sits unzoomed (the brush's circle keeps that size on screen).
struct CutoutPictureMarks: View {
    let model: EditorModel
    let rect: CGRect
    var fitted: CGRect?

    var body: some View {
        let desk = model.cutoutDesk
        ZStack {
            // The choice and its join together (대표 2026-11-27): the red wash, and over it the band Blend width makes.
            if let wash = model.blendOverlay() { mark(wash) }
            if model.cutoutHasPixels, let band = model.blendBand() { mark(band) }
            StrokeMarks(trace: desk.trace, rect: rect, showsBrush: desk.showsBrush, erasing: desk.tool == .erase,
                        sizingBrush: desk.sizingBrush, diameter: CGFloat(CutoutDesk.brushDiameter(desk.brush, fitted: fitted ?? rect)))
        }
    }

    private func mark(_ image: UIImage) -> some View {
        Image(uiImage: image).resizable().frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
    }
}

/// Where a finger is drawing: the lasso's line so far and the brush's centre (0...1 on the picture).
@Observable final class StrokeTrace {
    var loop: [CGPoint] = []
    var brushAt: CGPoint?
}

/// The lasso's dashed line and the brush's circle over the picture. The brush keeps its size on screen at any zoom (the stroke is
/// made thinner as the picture is enlarged).
struct StrokeMarks: View {
    let trace: StrokeTrace
    let rect: CGRect
    let showsBrush: Bool
    let erasing: Bool
    let sizingBrush: Bool
    let diameter: CGFloat

    var body: some View {
        ZStack {
            if trace.loop.count > 1 {
                Path { path in path.addLines(trace.loop.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }) }
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 4]))
                    .shadow(color: .black.opacity(0.6), radius: 1)
            }
            if showsBrush, let centre = trace.brushAt ?? (sizingBrush ? CGPoint(x: 0.5, y: 0.5) : nil) {
                ZStack {
                    if !erasing { Circle().fill(Style.rose.opacity(0.18)) }
                    Circle().stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: erasing ? [5, 4] : []))
                    Circle().stroke(Color.black.opacity(0.35), lineWidth: 1).padding(-1.5)
                }
                .frame(width: diameter, height: diameter)
                .position(CGPoint(x: rect.minX + centre.x * rect.width, y: rect.minY + centre.y * rect.height))
                .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}
