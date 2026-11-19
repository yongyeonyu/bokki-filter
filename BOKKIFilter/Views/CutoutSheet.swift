import SwiftUI

/// Choose the part of the photo that takes the look: tap a thing, draw a loop round it, paint with the brush, take away with the
/// eraser. Two fingers zoom and move the picture for fine work. The picture shows the result with the chosen part in red; below
/// are the width of the join and what the rest keeps of the look.
struct CutoutSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    private enum Tool: String, CaseIterable { case pick = "Pick", lasso = "Lasso", brush = "Brush", erase = "Erase" }
    @State private var tool = Tool.pick
    @State private var brush = 0.04
    @State private var last: CGPoint?
    @State private var loop: [CGPoint] = []
    @State private var zoom = CanvasZoom()
    @State private var working = false
    /// A filter slider is being dragged: the chosen part is shown by its edge only, so the photo can be judged.
    @State private var adjusting = false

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
            editBar
            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bokki.filter.cutout.tool")
            if tool == .brush || tool == .erase { slider("Brush", value: $brush, range: 0.01...0.12, id: "brush") }
            slider("Blend width", adjusts: true, value: Binding(get: { model.cutout?.feather ?? 0 }, set: { model.setBlend($0) }),
                   range: Cutout.featherRange, id: "blend")
            slider("Selected filter", adjusts: true, value: Binding(get: { model.cutout?.inside ?? 1 }, set: { model.setInside($0) }), range: 0...1, id: "inside")
            slider("Background filter", adjusts: true, value: Binding(get: { model.cutout?.outside ?? 0 }, set: { model.setOutside($0) }), range: 0...1, id: "outside")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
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
                if loop.count > 1 {
                    Path { path in path.addLines(loop.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }) }
                        .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 4]))
                        .shadow(color: .black.opacity(0.6), radius: 1)
                        .allowsHitTesting(false)
                }
                CutoutTouchSurface(
                    onTap: { point in
                        guard tool == .pick, rect.width > 0, !working else { return }
                        let at = CanvasZoom.normalized(point, in: rect)
                        Task { working = true; await model.selectSubject(at: at); working = false }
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
        case .pick: return
        case .lasso:
            switch phase {
            case .began: loop = [point]
            case .changed: loop.append(point)
            case .ended:
                let drawn = loop + [point]
                loop = []
                Task { working = true; await model.selectInLoop(drawn); working = false }
            case .cancelled: loop = []
            }
        case .brush, .erase:
            switch phase {
            case .began:
                model.beginCutoutStroke()
                last = nil
                fallthrough
            case .changed:
                model.paintCutout(from: last ?? point, to: point, radius: brush / Double(zoom.scale), erase: tool == .erase)
                last = point
            case .ended: last = nil
            case .cancelled:
                last = nil
                model.cancelCutoutStroke()
            }
        }
    }

    private func slider(_ title: String, adjusts: Bool = false, value: Binding<Double>, range: ClosedRange<Double>, id: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 124, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { if adjusts { adjusting = $0 } }).accessibilityLabel(title).accessibilityIdentifier("bokki.filter.cutout.\(id)")
            Text(verbatim: String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }
}
