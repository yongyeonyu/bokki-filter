import CoreImage
import Foundation

/// The open movie's basic adjustments, read by the preview composition on every frame (like `VideoBlur`): moving a slider
/// changes this box and a paused movie is drawn again, without building a new composition. The framing changes the picture's
/// size, so it is given to the composition when it is built instead.
final class VideoPicture: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = PictureAdjust()

    var adjust: PictureAdjust {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    var isEmpty: Bool { adjust.isEmpty }
}

/// The open movie's live look strength and face protection switch, read by `VideoFilter.previewComposition` on every frame
/// so dragging the strength slider or toggling face protection updates the playing preview immediately without rebuilding
/// `AVVideoComposition` or restarting `AVPlayerItem`'s pipeline.
final class VideoLookControls: @unchecked Sendable {
    private let lock = NSLock()
    private var storedIntensity = 1.0
    private var storedUsesFaces = true

    init(intensity: Double = 1.0, usesFaces: Bool = true) {
        storedIntensity = intensity
        storedUsesFaces = usesFaces
    }

    var values: (intensity: Double, usesFaces: Bool) {
        lock.withLock { (storedIntensity, storedUsesFaces) }
    }

    func set(intensity: Double, usesFaces: Bool) {
        lock.withLock {
            storedIntensity = intensity
            storedUsesFaces = usesFaces
        }
    }
}

extension VideoBlur {
    /// A frame as the file stores it, turned upright by the track's `transform` and moved to (0, 0): the way it is seen, which
    /// is the way it is framed. Unchanged when the track is not turned.
    static func uprightFrame(_ image: CIImage, turned transform: CGAffineTransform) -> CIImage {
        let turn = uprightTurn(transform)
        let extent = image.extent
        guard !turn.isIdentity, !extent.isInfinite else { return image }
        let turned = image.transformed(by: turn)
        return turned.transformed(by: CGAffineTransform(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }
}

extension VideoFilter {
    /// The size a movie of `size` (as stored) turned by `transform` is seen at.
    static func uprightSize(_ size: CGSize, transform: CGAffineTransform) -> CGSize {
        ExportSettings.isQuarterTurn(transform) ? CGSize(width: size.height, height: size.width) : size
    }
}
