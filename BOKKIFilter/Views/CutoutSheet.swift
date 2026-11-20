import CameraLUTRender
import SwiftUI

/// Choose the part of the photo that takes the look: tap a thing, draw a loop round it, paint with the brush, take away with the
/// eraser. Two fingers zoom and move the picture for fine work. The picture shows the result with the chosen part in red; below
/// are the width of the join and how much look each part takes. The flag before each part opens a small list of looks, so the
/// chosen part and the background can each have their own.
struct CutoutSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    private enum Tool: String, CaseIterable { case pick = "Pick", lasso = "Lasso", colour = "Colour", brush = "Brush", erase = "Erase" }
    @State private var tool = Tool.pick
    @State private var brush = 0.04
    @State private var last: CGPoint?
    /// The lasso's line and the brush's place while a finger moves. Only `StrokeMarks` reads them, so a touch tick redraws
    /// those marks and not the whole sheet.
    @State private var trace = StrokeTrace()
    /// The Brush size slider is held: the circle is shown in the middle of the picture.
    @State private var sizingBrush = false
    /// Brush or Erase is waiting for a tap on the photo to take its colour.
    @State private var pickingColour = false
    @State private var zoom = CanvasZoom()
    @State private var working = false
    /// A filter slider is being dragged: the chosen part is shown by its edge only, so the photo can be judged.
    @State private var adjusting = false
    /// The part whose look is being chosen: the list of looks is up and the picture smaller.
    @State private var choosing: EditorModel.CutoutPart?

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { Task { working = true; await model.selectSubject(); working = false } } label: { Text("Subject") }
                    .disabled(working)
                    .accessibilityIdentifier("bokki.filter.cutout.subject")
                Spacer()
                Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("bokki.filter.cutout.done")
            }
            .font(.system(.subheadline, design: .rounded))
            .frame(minHeight: 44)
            canvas
            if let choosing {
                LookChoice(model: model, part: choosing, strength: strength(choosing), adjusting: $adjusting) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { self.choosing = nil }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Group {
                    editBar
                    Picker("Tool", selection: $tool) {
                        ForEach(Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("bokki.filter.cutout.tool")
                    if tool == .pick {
                        slider("Sensitivity", value: Binding(get: { model.pickSensitivity }, set: { model.pickSensitivity = $0 }),
                               range: 0...1, id: "sensitivity", step: 0.5)
                    }
                    if tool == .lasso {
                        Toggle("Magnetic", isOn: $model.magneticLasso)
                            .font(.system(.footnote, design: .rounded))
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("bokki.filter.cutout.magnetic")
                        if model.magneticLasso {
                            slider("Sensitivity", value: $model.lassoSensitivity, range: 0...1, id: "lasso-sensitivity")
                        }
                    }
                    if tool == .colour {
                        colourRow(hint: model.cutoutColour == nil ? "Tap a colour in the photo." : "Tap another colour to add it.")
                        slider("Range", value: $model.colourRange, range: 0...1, id: "colour-range",
                               editing: { if !$0 { model.redoColourRange() } })
                    }
                    if tool == .brush || tool == .erase {
                        slider("Brush", value: $brush, range: 0.01...0.12, id: "brush", editing: { sizingBrush = $0 })
                        brushColourMenu
                        if model.brushColourOnly, model.cutoutColour != nil {
                            slider("Range", value: $model.colourRange, range: 0...1, id: "brush-colour-range")
                        }
                    }
                    slider("Blend width", adjusts: true, value: Binding(get: { model.cutout?.feather ?? 0 }, set: { model.setBlend($0) }),
                           range: Cutout.featherRange, id: "blend")
                    slider("Selected filter", part: .inside, adjusts: true, value: strength(.inside), range: 0...1, id: "inside")
                    slider("Background filter", part: .outside, adjusts: true, value: strength(.outside), range: 0...1, id: "outside")
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
        .onChange(of: adjusting) { model.dragging = adjusting }
        .onDisappear { model.dragging = false }
    }

    /// Clear on the left; Undo and Redo as round buttons on the right, just under the picture where the thumb is.
    private var editBar: some View {
        HStack(spacing: 10) {
            Button { model.clearCutout() } label: {
                Label("Clear", systemImage: "xmark.circle")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(Color.white.opacity(0.85), in: Capsule())
                    .overlay(Capsule().stroke(Style.rose.opacity(0.35), lineWidth: 1))
            }
            .disabled(!model.cutoutHasPixels || working)
            .accessibilityIdentifier("bokki.filter.cutout.clear")
            Spacer()
            roundButton("arrow.uturn.backward", label: "Undo", id: "undo", enabled: model.cutoutHistory.canUndo) { model.undoCutout() }
            roundButton("arrow.uturn.forward", label: "Redo", id: "redo", enabled: model.cutoutHistory.canRedo) { model.redoCutout() }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Style.rose)
    }

    private func roundButton(_ symbol: String, label: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay(Circle().stroke(Style.rose.opacity(0.35), lineWidth: 1))
                .opacity(enabled && !working ? 1 : 0.35)
        }
        .disabled(!enabled || working)
        .accessibilityLabel(label)
        .accessibilityIdentifier("bokki.filter.cutout.\(id)")
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let picture = model.graded ?? model.original
            let size = picture?.size ?? .zero
            let fitted = SplitCompare.fittedRect(content: size, in: proxy.size)
            let rect = zoom.shown(fitted, in: proxy.size)
            ZStack {
                if let picture {
                    Image(uiImage: picture).resizable().frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                }
                if adjusting, model.cutoutHasPixels, let outline = model.cutoutOutline() {
                    Image(uiImage: outline).resizable().frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
                } else if !adjusting, let overlay = model.cutoutOverlay {
                    Image(uiImage: overlay).resizable().frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
                }
                StrokeMarks(trace: trace, rect: rect, showsBrush: tool == .brush || tool == .erase, erasing: tool == .erase,
                            sizingBrush: sizingBrush, diameter: CGFloat(Self.brushDiameter(brush, fitted: fitted)))
                CutoutTouchSurface(
                    onTap: { point in
                        guard rect.width > 0, !working else { return }
                        let at = CanvasZoom.normalized(point, in: rect)
                        switch tool {
                        case .pick: Task { working = true; await model.selectSubject(at: at); working = false }
                        case .colour: Task { working = true; await model.selectColour(at: at); working = false }
                        case .brush, .erase:
                            guard pickingColour else { return }
                            Task { working = true; await model.pickCutoutColour(at: at); pickingColour = false; working = false }
                        case .lasso: return
                        }
                    },
                    onDraw: { phase, point in draw(phase, CanvasZoom.normalized(point, in: rect)) },
                    onPinch: { factor, anchor, moved in zoom.pinch(by: factor, at: anchor, moved: moved, fitted: fitted, bounds: proxy.size) })
                if working { ProgressView().controlSize(.large).allowsHitTesting(false) }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cut-out picture")
            .accessibilityHint("Tap a thing to choose it, draw a loop round it, or paint with the brush. Pinch to zoom.")
            .accessibilityValue(zoom.scale > 1 ? "Zoomed \(Int((zoom.scale * 100).rounded()))%" : "")
            .accessibilityIdentifier("bokki.filter.cutout.canvas")
        }
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// One finger moving: the lasso's line, or the brush. The brush keeps its size on screen, so zooming in paints finer.
    private func draw(_ phase: CutoutTouchSurface.Phase, _ point: CGPoint) {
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
                model.paintCutout(from: last ?? point, to: point, radius: brush / Double(zoom.scale), erase: tool == .erase)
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
        HStack(spacing: 10) {
            Text("Colour").font(.system(.footnote, design: .rounded)).frame(width: 156, alignment: .leading)
            Menu {
                Button { model.brushColourOnly = false; pickingColour = false } label: {
                    if model.brushColourOnly { Text("Any colour") } else { Label("Any colour", systemImage: "checkmark") }
                }
                Button { model.brushColourOnly = true; pickingColour = false } label: {
                    if model.brushColourOnly { Label("Picked colour", systemImage: "checkmark") } else { Text("Picked colour") }
                }
                .disabled(model.cutoutColour == nil)
                Button { pickingColour = true } label: { Label("Pick a colour from the photo", systemImage: "eyedropper") }
            } label: {
                HStack(spacing: 8) {
                    if model.brushColourOnly { swatch }
                    Text(pickingColour ? "Tap the photo" : model.brushColourOnly ? "Picked colour" : "Any colour")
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
            .accessibilityIdentifier("bokki.filter.cutout.brush-colour")
            Spacer(minLength: 0)
        }
    }

    /// The circle the brush paints, in screen points: `brush` is a share of the picture's short side as it fits the screen.
    static func brushDiameter(_ brush: Double, fitted: CGRect) -> Double {
        2 * brush * Double(min(fitted.width, fitted.height))
    }

    private func strength(_ part: EditorModel.CutoutPart) -> Binding<Double> {
        part == .inside
            ? Binding(get: { model.cutout?.inside ?? 1 }, set: { model.setInside($0) })
            : Binding(get: { model.cutout?.outside ?? 0 }, set: { model.setOutside($0) })
    }

    private func slider(_ title: String, part: EditorModel.CutoutPart? = nil, adjusts: Bool = false, value: Binding<Double>,
                        range: ClosedRange<Double>, id: String, step: Double? = nil,
                        editing: ((Bool) -> Void)? = nil) -> some View {
        HStack(spacing: 10) {
            Group {
                if let part {
                    // The part's look: its flag, and a tap opens the list of looks.
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { choosing = part }
                    } label: {
                        HStack(spacing: 6) {
                            LookFlag(look: model.cutoutLook(part))
                            Text(title).font(.system(.footnote, design: .rounded)).foregroundStyle(Style.ink).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title) look: \(model.cutoutLook(part)?.name ?? "None")")
                    .accessibilityHint("Choose the look")
                    .accessibilityIdentifier("bokki.filter.cutout.look.\(id)")
                } else {
                    Text(title).font(.system(.footnote, design: .rounded))
                }
            }
            .frame(width: 156, alignment: .leading)
            Group {
                if let step { Slider(value: value, in: range, step: step, onEditingChanged: { if adjusts { adjusting = $0 }; editing?($0) }) }
                else { Slider(value: value, in: range, onEditingChanged: { if adjusts { adjusting = $0 }; editing?($0) }) }
            }
            .accessibilityLabel(title).accessibilityIdentifier("bokki.filter.cutout.\(id)")
            Text(verbatim: String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }
}

/// A look's flag, or the mark of its kind when it has none (the original, your own looks).
private struct LookFlag: View {
    let look: FilterLook?

    var body: some View {
        Group {
            if let look, let flag = CameraLUTPresets.flag(forIdentifier: look.id) {
                Text(flag).font(.system(size: 18))
            } else {
                Image(systemName: look.flatMap { LookKind.symbol(for: $0)?.symbol } ?? "circle.dashed")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Style.rose)
            }
        }
        .frame(width: 30, height: 30)
        .background(Color.white.opacity(0.9), in: Circle())
        .overlay(Circle().stroke(Style.rose.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// The small list of looks that comes up from the bottom for one part: each look's picture, flag and name, and that part's
/// strength under them.
private struct LookChoice: View {
    @Bindable var model: EditorModel
    let part: EditorModel.CutoutPart
    let strength: Binding<Double>
    @Binding var adjusting: Bool
    let close: () -> Void

    private var looks: [FilterLook] { [plainLook] + model.looks.filter { $0.id != plainLook.id } }

    var body: some View {
        let current = model.cutoutLook(part)?.id
        VStack(spacing: 10) {
            HStack {
                Text(part == .inside ? "Selected look" : "Background look")
                    .font(.system(.subheadline, design: .rounded, weight: .bold)).foregroundStyle(Style.ink)
                Spacer()
                Button("Done", action: close).font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .frame(minHeight: 44).accessibilityIdentifier("bokki.filter.cutout.looks.done")
            }
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(looks) { look in
                            let isOn = look.id == current
                            Button { model.setCutoutLook(part, to: look) } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Style.sky.opacity(0.18)
                                        if let image = model.thumbnails[look.id] ?? (look.id == plainLook.id ? model.original : nil) {
                                            Image(uiImage: image).resizable().scaledToFill()
                                        }
                                    }
                                    .frame(width: 64, height: 64).clipShape(Circle())
                                    .overlay(Circle().stroke(isOn ? Style.rose : .white, lineWidth: isOn ? 3 : 2))
                                    HStack(spacing: 2) {
                                        if let flag = CameraLUTPresets.flag(forIdentifier: look.id) { Text(flag).font(.system(size: 11)) }
                                        Text(look.name).font(.system(size: 12, weight: isOn ? .bold : .regular, design: .rounded))
                                            .foregroundStyle(isOn ? Style.ink : Style.faded).lineLimit(1)
                                    }
                                    .frame(maxWidth: 84)
                                }
                                .frame(width: 84)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(look.id)
                            .accessibilityLabel(look.name)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityIdentifier("bokki.filter.cutout.pick.\(look.id)")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .frame(height: 104)
                .onAppear { if let current { reader.scrollTo(current, anchor: .center) } }
            }
            HStack(spacing: 10) {
                Text("Strength").font(.system(.footnote, design: .rounded)).frame(width: 72, alignment: .leading)
                Slider(value: strength, in: 0...1, onEditingChanged: { adjusting = $0 })
                    .accessibilityLabel(part == .inside ? "Selected filter" : "Background filter")
                    .accessibilityIdentifier("bokki.filter.cutout.looks.strength")
                Text(verbatim: String(format: "%.0f%%", strength.wrappedValue * 100))
                    .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
            }
        }
        .padding(14)
        .frame(minHeight: 300, alignment: .top)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Where a finger is drawing: the lasso's line so far and the brush's centre (0...1 on the picture).
@Observable final class StrokeTrace {
    var loop: [CGPoint] = []
    var brushAt: CGPoint?
}

/// The lasso's dashed line and the brush's circle over the picture. The brush keeps its size on screen at any zoom (the stroke is
/// made thinner as the picture is enlarged).
private struct StrokeMarks: View {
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
