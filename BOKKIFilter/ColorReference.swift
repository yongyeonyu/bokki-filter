import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO

/// Where the colour reference in use came from.
enum ColorReferenceSource: Sendable, Equatable {
    /// Written into the photo or video itself by BOKKI CAM.
    case metadata
    /// Taken from a separate reference shot the person chose.
    case referenceShot
}

/// A colour reference together with where it came from. Filter-side layer over the engine's `CameraColorReference`.
struct ActiveColorReference: Sendable, Equatable {
    var reference: CameraColorReference
    var source: ColorReferenceSource

    init(_ reference: CameraColorReference, source: ColorReferenceSource = .metadata) {
        self.reference = reference
        self.source = source
    }

    /// The correction to run before a look, or nil when it is off or when the pixels already carry it
    /// (`appliedToPixels`): a correction is never applied twice. Photo, video and batch all use this closure.
    func correction(enabled: Bool) -> (@Sendable (CIImage) -> CIImage)? {
        guard enabled, !reference.appliedToPixels else { return nil }
        let matrix = reference.matrix
        return { CameraColorReference.apply(matrix: matrix, to: $0) }
    }

    /// The reference an output carries: flagged `appliedToPixels` when Filter applied it, otherwise unchanged.
    func output(correctionApplied: Bool) -> CameraColorReference {
        guard correctionApplied else { return reference }
        var copy = reference
        copy.appliedToPixels = true
        return copy
    }
}

enum ColorReferences {
    /// The reference BOKKI CAM wrote into a photo (HEIC, JPEG, DNG, ...), if any.
    static func read(photoData: Data) -> CameraColorReference? {
        CameraColorReference.reference(inImageData: photoData)
    }

    /// The reference in a movie's asset-level metadata, whatever the container's metadata format.
    static func read(videoAsset: AVAsset) async -> CameraColorReference? {
        var items: [AVMetadataItem] = []
        if let common = try? await videoAsset.load(.metadata) { items += common }
        if let formats = try? await videoAsset.load(.availableMetadataFormats) {
            for format in formats {
                if let more = try? await videoAsset.loadMetadata(for: format) { items += more }
            }
        }
        return await CameraColorReference.loadReference(from: items)
    }

    /// Photo metadata for an output: the source's XMP, with the reference re-written as `appliedToPixels`
    /// when Filter applied the correction. Without a correction the source's metadata (and so the
    /// reference in it) is carried unchanged.
    static func photoMetadata(source: CGImageMetadata?, active: ActiveColorReference?, correctionApplied: Bool) -> CGImageMetadata? {
        guard correctionApplied, let active else { return source }
        return try? active.output(correctionApplied: true).writing(into: source)
    }

    /// The same for data already encoded: writes the output reference without touching the pixels.
    /// Returns `data` unchanged when nothing needs writing or the container refuses it.
    static func writing(_ active: ActiveColorReference?, correctionApplied: Bool, intoImageData data: Data) -> Data {
        guard correctionApplied, let active else { return data }
        return active.output(correctionApplied: true).embedding(inImageData: data) ?? data
    }

    /// Movie metadata items for an output file: the source's items with the reference item replaced by
    /// the `appliedToPixels` one when Filter applied the correction, otherwise returned unchanged.
    /// Pure; the video path passes the result to its writer.
    static func videoMetadata(replacing items: [AVMetadataItem], active: ActiveColorReference?, correctionApplied: Bool) -> [AVMetadataItem] {
        guard correctionApplied, let active,
              let item = try? active.output(correctionApplied: true).quickTimeMetadataItem() else { return items }
        return items.filter { !isReferenceItem($0) } + [item]
    }

    /// What a movie export's `outputMetadata` takes: nil when the correction is not applied (the source's items stay), otherwise the
    /// items with the reference re-written as `appliedToPixels`.
    static func videoMetadataWriter(active: ActiveColorReference?, correctionApplied: Bool) -> (@Sendable ([AVMetadataItem]) -> [AVMetadataItem])? {
        guard correctionApplied, active != nil else { return nil }
        return { videoMetadata(replacing: $0, active: active, correctionApplied: true) }
    }

    private static func isReferenceItem(_ item: AVMetadataItem) -> Bool {
        if item.identifier == CameraColorReference.quickTimeIdentifier { return true }
        return (item.key as? String) == "com.bokki.colorreference" && item.keySpace == .quickTimeMetadata
    }
}
