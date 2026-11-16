import AVFoundation
import SwiftUI

/// The picture or the playing movie. Hold to see it as it came; swipe to go to the next city.
struct PictureSurface: View {
    let model: EditorModel

    var body: some View {
        let shown = model.comparing ? model.original : (model.graded ?? model.original)
        ZStack {
            if let player = model.player {
                VideoSurface(player: player, firstFrame: model.firstFrame).allowsHitTesting(false)
                    .accessibilityIdentifier("bokki.filter.picture")
            } else if let shown {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .accessibilityIdentifier("bokki.filter.picture")
            }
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
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            model.step(value.translation.width < 0 ? 1 : -1)
        })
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
