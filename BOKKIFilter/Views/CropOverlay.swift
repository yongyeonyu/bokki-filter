import SwiftUI

/// The crop box on the picture while the Crop tab is open: outside the box is dimmed, the box has corner and side handles
/// (44 pt to touch), dragging inside moves it, and the thirds grid shows only while it is dragged (Apple Photos, Lightroom).
/// `rect` is the picture's own rectangle on screen (the whole canvas is shown while cropping).
struct CropOverlay: View {
    let model: EditorModel
    let rect: CGRect
    /// The box when the current drag began; nil between drags.
    @State private var start: CGRect?

    var body: some View {
        let crop = model.picture.geometry.crop
        let box = Self.screenRect(crop, in: rect)
        ZStack(alignment: .topLeading) {
            // The dimmed outside: the picture with the box cut out.
            Path { path in
                path.addRect(rect)
                path.addRect(box)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
            .allowsHitTesting(false)
            Rectangle().stroke(Color.white, lineWidth: 1.5)
                .frame(width: box.width, height: box.height)
                .position(x: box.midX, y: box.midY)
                .allowsHitTesting(false)
            if model.croppingNow { grid(box) }
            corners(box)
            // Inside: moves the box. Under the handles so a corner wins.
            Rectangle().fill(Color.white.opacity(0.001))
                .frame(width: max(box.width - 44, 1), height: max(box.height - 44, 1))
                .position(x: box.midX, y: box.midY)
                .gesture(drag(.inside))
                .accessibilityHidden(true)
            ForEach(PictureGeometry.Handle.allCases.filter { $0 != .inside }, id: \.self) { handle in
                let point = Self.point(of: handle, in: box)
                Color.white.opacity(0.001)
                    .frame(width: 44, height: 44)
                    .position(point)
                    .gesture(drag(handle))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Crop box")
        .accessibilityValue(Self.spokenBox(crop))
        .accessibilityIdentifier("bokki.filter.crop.box")
    }

    private func drag(_ handle: PictureGeometry.Handle) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("bokki.split"))
            .onChanged { value in
                if start == nil { start = model.picture.geometry.crop; model.croppingNow = true }
                guard let start, rect.width > 0, rect.height > 0 else { return }
                model.dragCrop(handle, from: start, by: CGSize(width: value.translation.width / rect.width,
                                                               height: value.translation.height / rect.height))
            }
            .onEnded { _ in
                start = nil
                model.endCropDrag()
            }
    }

    private func grid(_ box: CGRect) -> some View {
        Path { path in
            for i in 1...2 {
                let x = box.minX + box.width * CGFloat(i) / 3, y = box.minY + box.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: box.minY)); path.addLine(to: CGPoint(x: x, y: box.maxY))
                path.move(to: CGPoint(x: box.minX, y: y)); path.addLine(to: CGPoint(x: box.maxX, y: y))
            }
        }
        .stroke(Color.white.opacity(0.7), lineWidth: 0.75)
        .allowsHitTesting(false)
    }

    /// Thick L marks at the corners, so the box reads as something to grab.
    private func corners(_ box: CGRect) -> some View {
        let l: CGFloat = min(22, box.width / 3, box.height / 3)
        return Path { path in
            for (corner, dx, dy) in [(CGPoint(x: box.minX, y: box.minY), 1.0, 1.0), (CGPoint(x: box.maxX, y: box.minY), -1.0, 1.0),
                                     (CGPoint(x: box.maxX, y: box.maxY), -1.0, -1.0), (CGPoint(x: box.minX, y: box.maxY), 1.0, -1.0)] {
                path.move(to: CGPoint(x: corner.x + l * dx, y: corner.y))
                path.addLine(to: corner)
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + l * dy))
            }
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .square))
        .allowsHitTesting(false)
    }

    /// The box (0…1, top left) on screen.
    nonisolated static func screenRect(_ crop: CGRect, in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + crop.minX * rect.width, y: rect.minY + crop.minY * rect.height,
               width: crop.width * rect.width, height: crop.height * rect.height)
    }

    nonisolated static func point(of handle: PictureGeometry.Handle, in box: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: box.minX, y: box.minY)
        case .top: CGPoint(x: box.midX, y: box.minY)
        case .topRight: CGPoint(x: box.maxX, y: box.minY)
        case .right: CGPoint(x: box.maxX, y: box.midY)
        case .bottomRight: CGPoint(x: box.maxX, y: box.maxY)
        case .bottom: CGPoint(x: box.midX, y: box.maxY)
        case .bottomLeft: CGPoint(x: box.minX, y: box.maxY)
        case .left: CGPoint(x: box.minX, y: box.midY)
        case .inside: CGPoint(x: box.midX, y: box.midY)
        }
    }

    /// What VoiceOver says of the box: how much of the picture it keeps.
    nonisolated static func spokenBox(_ crop: CGRect) -> String {
        "\(Int((crop.width * 100).rounded())) by \(Int((crop.height * 100).rounded())) percent of the picture"
    }
}
