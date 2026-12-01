import CameraLUTRender
import SwiftUI

/// Separates the photo into two layers (대표 2026-11-26): tap a thing, draw a loop round it, paint with the brush, take away
/// with the eraser. Two fingers zoom and move the picture for fine work. The picture shows the chosen part in red; the switches and
/// the sliders are under it. Each layer's look and light effects are given in the light panel, not here.
struct CutoutSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var zoom = CanvasZoom()

    var body: some View {
        @Bindable var desk = model.cutoutDesk
        VStack(spacing: 8) {
            canvas
                .padding(.top, 8)
            // The switches and then the sliders, all under the picture (대표 2026-11-27).
            // Subject and Done share the tool line under the picture, as Reset and Done do in the light panel (대표 2026-12-01).
            CutoutToolSwitches(model: model, id: "bokki.filter.cutout",
                               onSubject: { Task { desk.working = true; await model.selectSubject(); desk.working = false } },
                               onDone: { dismiss() })
            CutoutToolSliders(model: model, id: "bokki.filter.cutout")
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .background(Style.paper)
        .tint(Style.rose)
        .presentationDetents([.large])
        // The editor's alert cannot show over this sheet: a failure here is told here.
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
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
        .background(Color.white.opacity(0.5), in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
    }
}
