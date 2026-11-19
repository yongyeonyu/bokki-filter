import SwiftUI

/// Choose the part of the photo that takes the look: tap a thing, paint with the brush, take away with the eraser. The
/// picture shows the result with the chosen part in red; below are the width of the join and what the rest keeps of the look.
struct CutoutSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    private enum Tool: String, CaseIterable { case pick = "Pick", brush = "Brush", erase = "Erase" }
    @State private var tool = Tool.pick
    @State private var brush = 0.04
    @State private var last: CGPoint?
    @State private var working = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Clear") { model.clearCutout() }
                    .disabled(!model.cutoutHasPixels)
                    .accessibilityIdentifier("bokki.filter.cutout.clear")
                Button { Task { working = true; await model.selectSubject(); working = false } } label: { Text("Subject") }
                    .padding(.leading, 12)
                    .disabled(working)
                    .accessibilityIdentifier("bokki.filter.cutout.subject")
                Spacer()
                Button("Done") { dismiss() }.fontWeight(.semibold).accessibilityIdentifier("bokki.filter.cutout.done")
            }
            .font(.system(.subheadline, design: .rounded))
            .frame(minHeight: 44)
            canvas
            Picker("Tool", selection: $tool) {
                ForEach(Tool.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("bokki.filter.cutout.tool")
            if tool != .pick { slider("Brush", value: $brush, range: 0.01...0.12, id: "brush") }
            slider("Blend width", value: Binding(get: { model.cutout?.feather ?? 0 }, set: { model.setBlend($0) }),
                   range: Cutout.featherRange, id: "blend")
            slider("Look outside", value: Binding(get: { model.cutout?.outside ?? 0 }, set: { model.setOutside($0) }), range: 0...1, id: "outside")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let picture = model.graded ?? model.original
            let size = picture?.size ?? .zero
            let rect = SplitCompare.fittedRect(content: size, in: proxy.size)
            ZStack {
                if let picture {
                    Image(uiImage: picture).resizable().frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                }
                if let overlay = model.cutoutOverlay {
                    Image(uiImage: overlay).resizable().frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY).allowsHitTesting(false)
                }
                if working { ProgressView().controlSize(.large) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard rect.width > 0, tool != .pick else { return }
                    let point = normalized(value.location, in: rect)
                    model.paintCutout(from: last ?? point, to: point, radius: brush, erase: tool == .erase)
                    last = point
                }
                .onEnded { value in
                    defer { last = nil }
                    guard rect.width > 0, tool == .pick else { return }
                    let point = normalized(value.location, in: rect)
                    Task { working = true; await model.selectSubject(at: point); working = false }
                })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cut-out picture")
            .accessibilityHint("Tap a thing to choose it, or paint with the brush")
            .accessibilityIdentifier("bokki.filter.cutout.canvas")
        }
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func normalized(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: min(1, max(0, (point.x - rect.minX) / rect.width)), y: min(1, max(0, (point.y - rect.minY) / rect.height)))
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, id: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title).accessibilityIdentifier("bokki.filter.cutout.\(id)")
            Text(verbatim: String(format: "%.0f%%", (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100))
                .font(.system(.caption, design: .monospaced)).frame(width: 40, alignment: .trailing)
        }
    }
}
