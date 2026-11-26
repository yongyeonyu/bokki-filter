import CameraLUTRender
import SwiftUI

/// Choose the part of the photo that takes the look: tap a thing, draw a loop round it, paint with the brush, take away with the
/// eraser. Two fingers zoom and move the picture for fine work. The picture shows the result with the chosen part in red; below
/// are the width of the join and how much look each part takes. The flag before each part opens a small list of looks, so the
/// chosen part and the background can each have their own.
struct CutoutSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = CanvasZoom()
    /// The part whose look is being chosen: the list of looks is up and the picture smaller.
    @State private var choosing: EditorModel.CutoutPart?

    var body: some View {
        @Bindable var desk = model.cutoutDesk
        VStack(spacing: 12) {
            HStack {
                Button { Task { desk.working = true; await model.selectSubject(); desk.working = false } } label: { Text("Subject") }
                    .disabled(desk.working)
                    .accessibilityIdentifier("bokki.filter.cutout.subject")
                Spacer()
                Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("bokki.filter.cutout.done")
            }
            .font(.system(.subheadline, design: .rounded))
            .frame(minHeight: 44)
            canvas
            if let choosing {
                LookChoice(model: model, part: choosing, strength: strength(choosing), adjusting: $desk.adjusting) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { self.choosing = nil }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Group {
                    CutoutToolControls(model: model, id: "bokki.filter.cutout")
                    slider("Selected filter", part: .inside, value: strength(.inside), range: 0...1, id: "inside")
                    slider("Background filter", part: .outside, value: strength(.outside), range: 0...1, id: "outside")
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
        .onChange(of: desk.adjusting) { model.dragging = desk.adjusting }
        .onDisappear { model.dragging = false; desk.adjusting = false }
    }

    private var canvas: some View {
        let desk = model.cutoutDesk
        return GeometryReader { proxy in
            let picture = model.graded ?? model.original
            let size = picture?.size ?? .zero
            let fitted = SplitCompare.fittedRect(content: size, in: proxy.size)
            let rect = zoom.shown(fitted, in: proxy.size)
            ZStack {
                if let picture {
                    Image(uiImage: picture).resizable().frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                }
                CutoutPictureMarks(model: model, rect: rect, fitted: fitted)
                CutoutTouchSurface(
                    onTap: { point in
                        guard rect.width > 0 else { return }
                        desk.tap(at: CanvasZoom.normalized(point, in: rect), model: model)
                    },
                    onDraw: { phase, point in desk.draw(phase, CanvasZoom.normalized(point, in: rect), zoom: zoom.scale, model: model) },
                    onPinch: { factor, anchor, moved in zoom.pinch(by: factor, at: anchor, moved: moved, fitted: fitted, bounds: proxy.size) })
                if desk.working { ProgressView().controlSize(.large).allowsHitTesting(false) }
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

    private func strength(_ part: EditorModel.CutoutPart) -> Binding<Double> {
        part == .inside
            ? Binding(get: { model.cutout?.inside ?? 1 }, set: { model.setInside($0) })
            : Binding(get: { model.cutout?.outside ?? 0 }, set: { model.setOutside($0) })
    }

    /// A part's look (its flag; a tap opens the list of looks) and how much of it the part takes.
    private func slider(_ title: String, part: EditorModel.CutoutPart, value: Binding<Double>, range: ClosedRange<Double>, id: String) -> some View {
        let desk = model.cutoutDesk
        return HStack(spacing: 10) {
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
            .frame(width: 156, alignment: .leading)
            Slider(value: value, in: range, onEditingChanged: { desk.adjusting = $0 })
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
