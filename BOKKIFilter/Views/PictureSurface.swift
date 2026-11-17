import AVFoundation
import SwiftUI

/// The picture or the playing movie. Hold to see it as it came; swipe to go to the next city.
struct PictureSurface: View {
    let model: EditorModel

    /// Where the line was when the current drag began, and where that touch landed (a new touch has another start location).
    @State private var dragStart: Double?
    @State private var dragOrigin: CGPoint?

    var body: some View {
        let showsSplit = model.splitOn && !model.comparing && (model.player != nil || model.original != nil)
        let shown = model.comparing ? model.original : (model.graded ?? model.original)
        GeometryReader { proxy in
            let rect = fitted(in: proxy.size)
            ZStack {
                if let player = model.player {
                    VideoSurface(player: player, firstFrame: model.firstFrame).allowsHitTesting(false)
                        .accessibilityIdentifier("bokki.filter.picture")
                } else if showsSplit, let original = model.original {
                    splitPhoto(original: original, graded: model.graded ?? original, rect: rect)
                        .accessibilityIdentifier("bokki.filter.picture")
                } else if let shown {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFit()
                        .accessibilityIdentifier("bokki.filter.picture")
                }
                if showsSplit {
                    splitLine(in: rect)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .coordinateSpace(name: "bokki.split")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // A touch alone changes nothing: the press is reported at once, the comparison waits for a real hold.
        .onLongPressGesture(minimumDuration: 0.12, perform: {}, onPressingChanged: { pressing in
            model.pressChanged(pressing)
        })
        // Holding is not possible with VoiceOver: the same comparison as an action.
        .accessibilityAction(named: model.comparing ? "Show with look" : "Show as it came") { model.comparing.toggle() }
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            // With the split line on, a horizontal drag belongs to the line.
            guard !model.splitOn else { return }
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            model.step(value.translation.width < 0 ? 1 : -1)
        })
    }

    // MARK: Split compare

    /// The picture's own rectangle inside the surface; the pictures are fitted, so the line must not use the whole surface.
    private func fitted(in bounds: CGSize) -> CGRect {
        let content: CGSize
        if model.player != nil {
            content = model.videoSize ?? model.player?.currentItem?.presentationSize ?? .zero
        } else {
            content = model.original?.size ?? .zero
        }
        let rect = SplitCompare.fittedRect(content: content, in: bounds)
        return rect == .zero ? CGRect(origin: .zero, size: bounds) : rect
    }

    /// Both pictures stacked; the original is cut off at the line.
    private func splitPhoto(original: UIImage, graded: UIImage, rect: CGRect) -> some View {
        ZStack {
            Image(uiImage: graded).resizable().frame(width: rect.width, height: rect.height)
            Image(uiImage: original).resizable().frame(width: rect.width, height: rect.height)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: rect.width * model.splitFraction)
                }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    private func splitLine(in rect: CGRect) -> some View {
        let x = rect.minX + rect.width * model.splitFraction
        return ZStack {
            captions(in: rect)
            ZStack {
                Rectangle().fill(.white).frame(width: 2)
                    .shadow(color: .black.opacity(0.45), radius: 2)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Style.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(.white))
                    .shadow(color: .black.opacity(0.3), radius: 3)
            }
            .frame(width: 44, height: rect.height)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("bokki.split"))
                    .onChanged { value in
                        // The same touch also starts the hold that shows the original; moving the line is not a hold.
                        model.pressChanged(false)
                        // A touch the system took away (a call, a swipe from the edge) never reports its end: a touch that
                        // begins somewhere else is a new drag, whatever the last one left behind.
                        if dragOrigin != value.startLocation || dragStart == nil {
                            dragOrigin = value.startLocation
                            dragStart = model.splitFraction
                        }
                        let start = dragStart ?? model.splitFraction
                        // The line follows the finger from where it was grabbed, not from the touch point.
                        let startX = rect.width * start
                        model.setSplit(SplitCompare.fraction(forDragAt: startX + value.translation.width, width: rect.width))
                    }
                    .onEnded { _ in dragStart = nil; dragOrigin = nil }
            )
            .position(x: x, y: rect.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Before and after divider")
            .accessibilityValue("\(Int((model.splitFraction * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.setSplit(SplitCompare.step(model.splitFraction, by: 0.1))
                case .decrement: model.setSplit(SplitCompare.step(model.splitFraction, by: -0.1))
                @unknown default: break
                }
            }
            .accessibilityIdentifier("bokki.filter.compare.handle")
        }
    }

    private func captions(in rect: CGRect) -> some View {
        ZStack {
            if model.splitFraction > 0.15 { caption("Before").position(x: rect.minX + 36, y: rect.minY + 18) }
            if model.splitFraction < 0.85 { caption("After").position(x: rect.maxX - 32, y: rect.minY + 18) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(.black.opacity(0.45)))
    }
}

/// A playing movie, fitted inside its space. The looped end of the file jumps back to the first frame.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let firstFrame: CMTime

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        /// `layerClass` makes the layer an `AVPlayerLayer`; the fallback is never used.
        var playerLayer: AVPlayerLayer { (layer as? AVPlayerLayer) ?? AVPlayerLayer() }
        var loop: NSObjectProtocol?
        var firstFrame = CMTime.zero
        deinit { if let loop { NotificationCenter.default.removeObserver(loop) } }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.firstFrame = firstFrame
        guard view.playerLayer.player !== player else { return }
        view.playerLayer.player = player
        if let loop = view.loop { NotificationCenter.default.removeObserver(loop) }
        view.loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                           object: player.currentItem, queue: .main) { [weak player, weak view] _ in
            player?.seek(to: view?.firstFrame ?? .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player?.play()
        }
    }
}
