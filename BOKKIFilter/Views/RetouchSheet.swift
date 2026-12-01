import SwiftUI

/// The Retouch screen (2026-12-01, 대표 승인: Meitu 무료 기능 전부, 벤치마킹 기반): four tools on one picture, like the
/// retouch tabs of Meitu and the Clean Up tool of Photos. Beauty has one slider for smoothing and one for brightening skin;
/// Spot removes what is tapped; Erase fills what is painted or looped as soon as the finger lifts; Restore revives faded colour
/// and finds scratches. Two fingers zoom. Hold the eye to see the photo as it came. Done puts the retouched photo in the editor.
struct RetouchSheet: View {
    @Bindable var model: EditorModel
    @State private var zoom = CanvasZoom()
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let desk = model.retouchDesk
        VStack(spacing: 8) {
            topBar(desk)
            canvas(desk)
            toolPicker(desk)
            controls(desk)
                .frame(minHeight: PanelType.column(118, typeSize), alignment: .top)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
        .interactiveDismissDisabled(desk.hasChanges || desk.working)
        .onDisappear { if model.showsRetouch { model.cancelRetouch() } }
    }

    // MARK: Top

    private func topBar(_ desk: RetouchDesk) -> some View {
        HStack(spacing: 4) {
            Button("Cancel") { model.cancelRetouch() }
                .accessibilityIdentifier("bokki.filter.retouch.cancel")
            Spacer()
            iconButton("arrow.uturn.backward", label: "Undo", id: "undo", enabled: desk.canUndo) { Task { await desk.undo() } }
            iconButton("arrow.uturn.forward", label: "Redo", id: "redo", enabled: desk.canRedo) { Task { await desk.redo() } }
            Spacer()
            Button("Done") { Task { await model.finishRetouch() } }
                .fontWeight(.semibold)
                .disabled(desk.working)
                .accessibilityIdentifier("bokki.filter.retouch.done")
        }
        .font(.system(.subheadline, design: .rounded))
        .frame(minHeight: 44)
    }

    private func iconButton(_ symbol: String, label: String, id: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier("bokki.filter.retouch.\(id)")
    }

    // MARK: Picture

    private func canvas(_ desk: RetouchDesk) -> some View {
        GeometryReader { proxy in
            let picture = desk.comparing ? (desk.before ?? desk.shown) : desk.shown
            let size = picture?.size ?? .zero
            let fitted = SplitCompare.fittedRect(content: size, in: proxy.size)
            let rect = zoom.shown(fitted, in: proxy.size)
            ZStack {
                if let picture {
                    Image(uiImage: picture).resizable().frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                }
                RetouchMarks(desk: desk, rect: rect, brushRadius: brushOnScreen(desk, rect: rect))
                CutoutTouchSurface(
                    onTap: { point in
                        guard rect.width > 0, desk.tool == .spot else { return }
                        let at = CanvasZoom.normalized(point, in: rect)
                        Task { await desk.heal(at: at, zoom: zoom.scale) }
                    },
                    onDraw: { phase, point in draw(desk, phase: phase, at: CanvasZoom.normalized(point, in: rect)) },
                    onPinch: { factor, anchor, moved in zoom.pinch(by: factor, at: anchor, moved: moved, fitted: fitted, bounds: proxy.size) })
                if desk.working || picture == nil { ProgressView().controlSize(.large).allowsHitTesting(false) }
                compareButton(desk)
                    .position(x: proxy.size.width - 30, y: proxy.size.height - 30)
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Retouch picture")
            .accessibilityHint(desk.tool.hint)
            .accessibilityIdentifier("bokki.filter.retouch.canvas")
        }
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
    }

    /// Held: the photo as it came in.
    private func compareButton(_ desk: RetouchDesk) -> some View {
        Image(systemName: desk.comparing ? "eye.fill" : "eye")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Style.ink)
            .frame(width: 44, height: 44)
            .background(.ultraThinMaterial, in: Circle())
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 60, perform: {}, onPressingChanged: { desk.comparing = $0 })
            .accessibilityElement()
            .accessibilityLabel("Hold to compare with the original")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("bokki.filter.retouch.compare")
    }

    private func brushOnScreen(_ desk: RetouchDesk, rect: CGRect) -> CGFloat {
        let picture = CGFloat(max(1, desk.pixels?.width ?? 1))
        let scale = rect.width / picture
        switch desk.tool {
        case .spot: return RetouchSession.spotRadius(size: desk.spotSize, shortSide: desk.shortSide, zoom: zoom.scale) * scale
        case .erase where desk.eraseMark == .brush:
            return RetouchSession.brushRadius(size: desk.brushSize, shortSide: desk.shortSide, zoom: zoom.scale) * scale
        default: return 0
        }
    }

    private func draw(_ desk: RetouchDesk, phase: CutoutTouchSurface.Phase, at point: CGPoint) {
        guard desk.tool == .erase, !desk.working else { return }
        switch phase {
        case .began:
            desk.stroke = [point]
            desk.finger = point
        case .changed:
            desk.stroke.append(point)
            desk.finger = point
        case .ended:
            let points = desk.stroke
            desk.finger = nil
            Task {
                await desk.erase(points, zoom: zoom.scale)
                desk.stroke = []
            }
        case .cancelled:
            desk.stroke = []
            desk.finger = nil
        }
    }

    // MARK: Tools

    private func toolPicker(_ desk: RetouchDesk) -> some View {
        HStack(spacing: 6) {
            ForEach(RetouchTool.allCases, id: \.self) { tool in
                let on = desk.tool == tool
                Button { desk.tool = tool; desk.note = nil } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.symbol).font(.system(size: 18))
                        Text(tool.title).font(PanelType.font(11, weight: on ? .semibold : .regular, typeSize)).lineLimit(1)
                    }
                    .foregroundStyle(on ? Style.rose : Style.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(on ? Style.rose.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(desk.working)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.retouch.tool.\(tool.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func controls(_ desk: RetouchDesk) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch desk.tool {
            case .beauty:
                Group {
                    slider("Smooth", value: desk.settings.smooth, id: "smooth", desk: desk) { desk.settings.smooth = $0 }
                    slider("Brighten", value: desk.settings.brighten, id: "brighten", desk: desk) { desk.settings.brighten = $0 }
                }
                .disabled(!desk.hasFaces)
                .opacity(desk.hasFaces ? 1 : 0.4)
                note(desk.note ?? desk.beautyNote)
            case .spot:
                sizeSlider("Size", value: desk.spotSize, id: "spot-size") { desk.spotSize = $0 }
                note(desk.note ?? desk.tool.hint)
            case .erase:
                Picker("Mark with", selection: Binding(get: { desk.eraseMark }, set: { desk.eraseMark = $0 })) {
                    Text("Brush").tag(EraseMark.brush)
                    Text("Lasso").tag(EraseMark.lasso)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bokki.filter.retouch.mark")
                sizeSlider("Size", value: desk.brushSize, id: "brush-size") { desk.brushSize = $0 }
                    .disabled(desk.eraseMark != .brush)
                    .opacity(desk.eraseMark == .brush ? 1 : 0.4)
                note(desk.note ?? desk.tool.hint)
            case .restore:
                slider("Colour", value: desk.settings.revive, id: "revive", desk: desk) { desk.settings.revive = $0 }
                Button { Task { await desk.findScratches() } } label: {
                    Label("Find Scratches", systemImage: "scribble.variable")
                        .font(PanelType.font(15, weight: .semibold, typeSize))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Style.rose.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Style.rose)
                .disabled(desk.working)
                .accessibilityIdentifier("bokki.filter.retouch.scratches")
                note(desk.note ?? desk.tool.hint)
            }
        }
    }

    private func slider(_ title: String, value: Double, id: String, desk: RetouchDesk, set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(PanelType.font(13, weight: .regular, typeSize)).foregroundStyle(Style.faded)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: PanelType.column(70, typeSize), alignment: .leading)
            Slider(value: Binding(get: { value }, set: { set(RetouchSettings.clamped($0)); desk.render() }), in: 0...1,
                   onEditingChanged: { $0 ? desk.grabSlider() : desk.releaseSlider() })
                .accessibilityLabel(title)
                .accessibilityValue("\(Int((value * 100).rounded())) percent")
                .accessibilityIdentifier("bokki.filter.retouch.\(id)")
            Text(verbatim: "\(Int((value * 100).rounded()))")
                .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
                .frame(width: PanelType.column(32, typeSize), alignment: .trailing)
        }
        .frame(minHeight: 36)
        .disabled(desk.working)
    }

    private func sizeSlider(_ title: String, value: Double, id: String, set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(PanelType.font(13, weight: .regular, typeSize)).foregroundStyle(Style.faded)
                .frame(width: PanelType.column(70, typeSize), alignment: .leading)
            Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(Style.faded)
            Slider(value: Binding(get: { value }, set: set), in: 0...1)
                .accessibilityLabel("\(title)")
                .accessibilityIdentifier("bokki.filter.retouch.\(id)")
            Image(systemName: "circle.fill").font(.system(size: 14)).foregroundStyle(Style.faded)
        }
        .frame(minHeight: 36)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(PanelType.font(12, weight: .regular, typeSize))
            .foregroundStyle(Style.faded)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("bokki.filter.retouch.note")
    }
}

/// The eraser's stroke or loop in red, and the brush circle under the finger.
private struct RetouchMarks: View {
    let desk: RetouchDesk
    let rect: CGRect
    let brushRadius: CGFloat

    var body: some View {
        Canvas { context, _ in
            let points = desk.stroke.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
            if points.count > 1 {
                var path = Path()
                path.addLines(points)
                if desk.eraseMark == .lasso {
                    path.closeSubpath()
                    context.fill(path, with: .color(Style.rose.opacity(0.35)))
                    context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                } else {
                    context.stroke(path, with: .color(Style.rose.opacity(0.5)),
                                   style: StrokeStyle(lineWidth: brushRadius * 2, lineCap: .round, lineJoin: .round))
                }
            }
            if let finger = desk.finger, brushRadius > 0 {
                let c = CGPoint(x: rect.minX + finger.x * rect.width, y: rect.minY + finger.y * rect.height)
                let circle = Path(ellipseIn: CGRect(x: c.x - brushRadius, y: c.y - brushRadius, width: brushRadius * 2, height: brushRadius * 2))
                context.stroke(circle, with: .color(.white), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
    }
}
