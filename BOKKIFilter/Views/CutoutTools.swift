import SwiftUI

/// The tools that choose a part of the photo, shared by the cut-out sheet and the Pick tab of the light panel (대표 2026-11-26):
/// which tool is in hand, the brush's size, and what a finger on the picture is doing. Both places choose the same part
/// (`EditorModel.cutout`), so a part chosen in one is the part in the other.
@MainActor @Observable final class CutoutDesk {
    enum Tool: String, CaseIterable { case pick = "Pick", lasso = "Lasso", colour = "Colour", brush = "Brush", erase = "Erase" }
    var tool = Tool.pick
    var brush = 0.04
    /// The Brush size slider is held: the circle is shown in the middle of the picture.
    var sizingBrush = false
    /// Brush or Erase is waiting for a tap on the photo to take its colour.
    var pickingColour = false
    var working = false
    /// Blend width (or a filter slider in the sheet) is being dragged: the chosen part is shown by its edge only.
    var adjusting = false
    /// The light panel's Pick tab is open: a finger on the main picture chooses instead of comparing or turning pages.
    var picksOnPicture = false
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

/// Clear, Undo and Redo; the tool row (Pick, Lasso, Colour, Brush, Erase); the chosen tool's own settings; Blend width. `id` is
/// the start of the accessibility identifiers (`bokki.filter.cutout` in the sheet, `bokki.filter.light.pick` in the light panel).
struct CutoutToolControls: View {
    @Bindable var model: EditorModel
    let id: String

    var body: some View {
        @Bindable var desk = model.cutoutDesk
        VStack(spacing: 12) {
            editBar
            Picker("Tool", selection: $desk.tool) {
                ForEach(CutoutDesk.Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("\(id).tool")
            if desk.tool == .pick {
                slider("Sensitivity", value: Binding(get: { model.pickSensitivity }, set: { model.pickSensitivity = $0 }),
                       range: 0...1, name: "sensitivity", step: 0.5)
            }
            if desk.tool == .lasso {
                Toggle("Magnetic", isOn: $model.magneticLasso)
                    .font(.system(.footnote, design: .rounded))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("\(id).magnetic")
                if model.magneticLasso {
                    slider("Sensitivity", value: $model.lassoSensitivity, range: 0...1, name: "lasso-sensitivity")
                }
            }
            if desk.tool == .colour {
                colourRow(hint: model.cutoutColour == nil ? "Tap a colour in the photo." : "Tap another colour to add it.")
                slider("Range", value: $model.colourRange, range: 0...1, name: "colour-range",
                       editing: { if !$0 { model.redoColourRange() } })
            }
            if desk.showsBrush {
                slider("Brush", value: $desk.brush, range: 0.01...0.12, name: "brush", editing: { desk.sizingBrush = $0 })
                brushColourMenu
                if model.brushColourOnly, model.cutoutColour != nil {
                    slider("Range", value: $model.colourRange, range: 0...1, name: "brush-colour-range")
                }
            }
            slider("Blend width", adjusts: true, value: Binding(get: { model.cutout?.feather ?? 0 }, set: { model.setBlend($0) }),
                   range: Cutout.featherRange, name: "blend")
        }
        .tint(Style.rose)
    }

    /// Clear on the left; Undo and Redo as round buttons on the right.
    private var editBar: some View {
        let working = model.cutoutDesk.working
        return HStack(spacing: 10) {
            Button { model.clearCutout() } label: {
                Label("Clear", systemImage: "xmark.circle")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Color.white.opacity(0.85), in: Capsule())
                    .overlay(Capsule().stroke(Style.rose.opacity(0.35), lineWidth: 1))
            }
            .disabled(!model.cutoutHasPixels || working)
            .accessibilityIdentifier("\(id).clear")
            Spacer()
            roundButton("arrow.uturn.backward", label: "Undo", name: "undo", enabled: model.cutoutHistory.canUndo) { model.undoCutout() }
            roundButton("arrow.uturn.forward", label: "Redo", name: "redo", enabled: model.cutoutHistory.canRedo) { model.redoCutout() }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Style.rose)
    }

    private func roundButton(_ symbol: String, label: String, name: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        let working = model.cutoutDesk.working
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay(Circle().stroke(Style.rose.opacity(0.35), lineWidth: 1))
                .opacity(enabled && !working ? 1 : 0.35)
        }
        .disabled(!enabled || working)
        .accessibilityLabel(label)
        .accessibilityIdentifier("\(id).\(name)")
    }

    /// The picked colour as a small round swatch (dashed when there is none yet), with a line of help.
    private func colourRow(hint: String) -> some View {
        HStack(spacing: 10) {
            swatch
            Text(hint).font(.system(.footnote, design: .rounded)).foregroundStyle(Style.faded)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
    }

    private var swatch: some View {
        Group {
            if let colour = model.cutoutColour {
                let c = ColourRange.rgb(colour)
                Circle().fill(Color(red: c.r, green: c.g, blue: c.b)).overlay(Circle().stroke(Color.white, lineWidth: 2))
            } else {
                Circle().stroke(Style.rose.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
        }
        .frame(width: 28, height: 28)
        .shadow(color: .black.opacity(0.2), radius: 1)
        .accessibilityHidden(true)
    }

    /// Brush and Erase on any colour, or only on the picked one; "Pick a colour" waits for a tap on the photo.
    private var brushColourMenu: some View {
        let desk = model.cutoutDesk
        return HStack(spacing: 10) {
            Text("Colour").font(.system(.footnote, design: .rounded)).frame(width: 156, alignment: .leading)
            Menu {
                Button { model.brushColourOnly = false; desk.pickingColour = false } label: {
                    if model.brushColourOnly { Text("Any colour") } else { Label("Any colour", systemImage: "checkmark") }
                }
                Button { model.brushColourOnly = true; desk.pickingColour = false } label: {
                    if model.brushColourOnly { Label("Picked colour", systemImage: "checkmark") } else { Text("Picked colour") }
                }
                .disabled(model.cutoutColour == nil)
                Button { desk.pickingColour = true } label: { Label("Pick a colour from the photo", systemImage: "eyedropper") }
            } label: {
                HStack(spacing: 8) {
                    if model.brushColourOnly { swatch }
                    Text(desk.pickingColour ? "Tap the photo" : model.brushColourOnly ? "Picked colour" : "Any colour")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .foregroundStyle(Style.ink)
                .padding(.horizontal, 12).frame(minHeight: 44)
                .background(Color.white.opacity(0.85), in: Capsule())
                .overlay(Capsule().stroke(Style.rose.opacity(0.35), lineWidth: 1))
            }
            .accessibilityLabel("Brush colour")
            .accessibilityValue(model.brushColourOnly ? "Picked colour" : "Any colour")
            .accessibilityIdentifier("\(id).brush-colour")
            Spacer(minLength: 0)
        }
    }

    private func slider(_ title: String, adjusts: Bool = false, value: Binding<Double>, range: ClosedRange<Double>, name: String,
                        step: Double? = nil, editing: ((Bool) -> Void)? = nil) -> some View {
        let desk = model.cutoutDesk
        return HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 156, alignment: .leading)
            Group {
                if let step { Slider(value: value, in: range, step: step, onEditingChanged: { if adjusts { desk.adjusting = $0 }; editing?($0) }) }
                else { Slider(value: value, in: range, onEditingChanged: { if adjusts { desk.adjusting = $0 }; editing?($0) }) }
            }
            .accessibilityLabel(title).accessibilityIdentifier("\(id).\(name)")
            Text(verbatim: String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }
}

/// The chosen part over a picture drawn at `rect`: in red, or by its edge while Blend width is dragged; the lasso's line and
/// the brush's circle. `fitted` is where the picture sits unzoomed (the brush's circle keeps that size on screen).
struct CutoutPictureMarks: View {
    let model: EditorModel
    let rect: CGRect
    var fitted: CGRect?

    var body: some View {
        let desk = model.cutoutDesk
        ZStack {
            if desk.adjusting, model.cutoutHasPixels, let outline = model.cutoutOutline() {
                Image(uiImage: outline).resizable().frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
            } else if !desk.adjusting, let overlay = model.cutoutOverlay {
                Image(uiImage: overlay).resizable().frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
            }
            StrokeMarks(trace: desk.trace, rect: rect, showsBrush: desk.showsBrush, erasing: desk.tool == .erase,
                        sizingBrush: desk.sizingBrush, diameter: CGFloat(CutoutDesk.brushDiameter(desk.brush, fitted: fitted ?? rect)))
        }
    }
}

/// The main picture while the light panel's Pick tab is open: the chosen part in red, and one finger chooses with the tool in
/// hand (no zoom here; the cut-out sheet has it).
struct LightPickPad: View {
    let model: EditorModel
    let rect: CGRect

    var body: some View {
        let desk = model.cutoutDesk
        ZStack {
            CutoutPictureMarks(model: model, rect: rect)
            CutoutTouchSurface(
                onTap: { point in
                    guard rect.width > 0 else { return }
                    desk.tap(at: CanvasZoom.normalized(point, in: rect), model: model)
                },
                onDraw: { phase, point in desk.draw(phase, CanvasZoom.normalized(point, in: rect), model: model) },
                onPinch: { _, _, _ in })
                .accessibilityElement()
                .accessibilityLabel("Choose a part")
                .accessibilityHint("Tap a thing to choose it, draw a loop round it, or paint with the brush.")
                .accessibilityIdentifier("bokki.filter.light.pick.canvas")
            if desk.working { ProgressView().controlSize(.large).allowsHitTesting(false) }
        }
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
