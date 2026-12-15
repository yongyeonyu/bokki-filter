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
    /// What a reference read from a file has to look like to be used: the current version, nine finite entries within
    /// ±4, rows that keep white near white, a matrix that can be undone, and short text fields (`isShortText`). A file is
    /// not trusted.
    static let entryLimit = 4.0
    static let minimumDeterminant = 0.05
    static let longestText = 128
    /// A character can carry any number of combining marks, so a text field is also held to this many UTF-8 bytes
    /// (128 characters of Hangul or of plain emoji still fit).
    static let longestTextBytes = 512

    /// A text field short enough to keep: at most `longestText` characters and `longestTextBytes` bytes.
    static func isShortText(_ text: String) -> Bool { text.count <= longestText && text.utf8.count <= longestTextBytes }

    /// `text` cut to whole characters until `isShortText` holds: what a name read from a file is kept as.
    static func shortened(_ text: String) -> String {
        var out = String(text.prefix(longestText))
        while out.utf8.count > longestTextBytes { out.removeLast() }
        return out
    }

    static func isSane(_ reference: CameraColorReference) -> Bool {
        guard reference.version == CameraColorReference.currentVersion, reference.matrix.count == 9,
              reference.matrix.allSatisfy({ $0.isFinite && abs($0) <= entryLimit }) else { return false }
        let m = reference.matrix
        for row in 0..<3 where !ChartReference.rowSumRange.contains(m[row * 3] + m[row * 3 + 1] + m[row * 3 + 2]) { return false }
        let det = m[0] * (m[4] * m[8] - m[5] * m[7]) - m[1] * (m[3] * m[8] - m[5] * m[6]) + m[2] * (m[3] * m[7] - m[4] * m[6])
        guard det.isFinite, abs(det) > minimumDeterminant else { return false }
        return [reference.deviceModel, reference.cameraID, reference.chartID, reference.focus ?? ""].allSatisfy(isShortText)
    }

    /// The reference BOKKI CAM wrote into a photo (HEIC, JPEG, DNG, ...), if any and if it passes `isSane`.
    static func read(photoData: Data) -> CameraColorReference? {
        CameraColorReference.reference(inImageData: photoData).flatMap { isSane($0) ? $0 : nil }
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
        return await CameraColorReference.loadReference(from: items).flatMap { isSane($0) ? $0 : nil }
    }

    /// Photo metadata for an output: the source's XMP, with the reference re-written as `appliedToPixels`
    /// when Filter applied the correction. Without a correction the source's metadata (and so the
    /// reference in it) is carried unchanged.
    static func photoMetadata(source: CGImageMetadata?, active: ActiveColorReference?, correctionApplied: Bool) -> CGImageMetadata? {
        guard correctionApplied, let active else { return source }
        if let written = try? active.output(correctionApplied: true).writing(into: source) { return written }
        // The write was refused: the rest of the metadata stays, and the old reference goes, so the corrected pixels
        // never carry a reference that says "not applied".
        return strippingReference(from: source)
    }

    /// A copy of `metadata` without the colour reference tag, whatever prefix the file used for it.
    static func strippingReference(from metadata: CGImageMetadata?) -> CGImageMetadata? {
        guard let metadata else { return nil }
        guard let mutable = CGImageMetadataCreateMutableCopy(metadata) else { return metadata }
        CameraColorReference.remove(from: mutable)
        return mutable
    }

    /// The same for data already encoded: writes the output reference without touching the pixels.
    /// Returns `data` unchanged when nothing needs writing or the container refuses it.
    static func writing(_ active: ActiveColorReference?, correctionApplied: Bool, intoImageData data: Data) -> Data {
        guard correctionApplied, let active else { return data }
        if let written = active.output(correctionApplied: true).embedding(inImageData: data) { return written }
        return strippingReference(fromImageData: data) ?? data
    }

    /// The encoded image with its colour reference tag removed and everything else copied as it is; nil when the
    /// container refuses the copy.
    static func strippingReference(fromImageData data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) == 1,
              let type = CGImageSourceGetType(source), let existing = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
              let stripped = strippingReference(from: existing) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, type, 1, nil),
              CGImageDestinationCopyImageSource(destination, source, [
                kCGImageDestinationMetadata: stripped, kCGImageDestinationMergeMetadata: false
              ] as CFDictionary, nil),
              CameraColorReference.reference(inImageData: output as Data) == nil else { return nil }
        return output as Data
    }

    /// Movie metadata items for an output file: the source's items with the reference item replaced by
    /// the `appliedToPixels` one when Filter applied the correction, otherwise returned unchanged.
    /// Pure; the video path passes the result to its writer.
    static func videoMetadata(replacing items: [AVMetadataItem], active: ActiveColorReference?, correctionApplied: Bool) -> [AVMetadataItem] {
        videoMetadata(replacing: items, active: active, correctionApplied: correctionApplied) { try $0.quickTimeMetadataItem() }
    }

    /// The same, with the item builder given (tests make it fail). When the applied reference cannot be built, the old
    /// reference item goes all the same, as for a photo: the corrected pixels never carry a reference that says "not applied".
    static func videoMetadata(replacing items: [AVMetadataItem], active: ActiveColorReference?, correctionApplied: Bool,
                              building: (CameraColorReference) throws -> AVMetadataItem) -> [AVMetadataItem] {
        guard correctionApplied, let active else { return items }
        let others = items.filter { !isReferenceItem($0) }
        guard let item = try? building(active.output(correctionApplied: true)) else { return others }
        return others + [item]
    }

    /// What a movie export's `outputMetadata` takes: with the correction applied, the items with the reference re-written as
    /// `appliedToPixels`. Without it, as for a photo: when the look (or a conversion or match) changes the pixels, a reference
    /// that is not marked applied is removed, so it is never applied on top of graded pixels when the file is opened again;
    /// when nothing changes the pixels the source's items stay (nil).
    static func videoMetadataWriter(active: ActiveColorReference?, correctionApplied: Bool,
                                    lookBaked: Bool = false, consumedSlate: Bool = false) -> (@Sendable ([AVMetadataItem]) -> [AVMetadataItem])? {
        if consumedSlate {
            let write = videoMetadataWriter(active: active, correctionApplied: correctionApplied, lookBaked: lookBaked)
            return { OsmoSlate.markConsumed(write?($0) ?? $0) }
        }
        if correctionApplied, active != nil {
            return { videoMetadata(replacing: $0, active: active, correctionApplied: true) }
        }
        guard lookBaked else { return nil }
        return { videoMetadata(strippingUnapplied: $0, active: active) }
    }

    /// The items without the colour reference item when it holds a reference that says it is not in the pixels; as for a photo,
    /// an item that holds no readable reference, or one already marked applied, stays. Items read from a file may not have
    /// their value loaded: then the reference read from that file (`active`, from `.metadata`) decides.
    static func videoMetadata(strippingUnapplied items: [AVMetadataItem], active: ActiveColorReference?) -> [AVMetadataItem] {
        guard items.contains(where: isReferenceItem) else { return items }
        guard let found = CameraColorReference.reference(in: items) ?? (active?.source == .metadata ? active?.reference : nil),
              !found.appliedToPixels else { return items }
        return items.filter { !isReferenceItem($0) }
    }

    private static func isReferenceItem(_ item: AVMetadataItem) -> Bool {
        if item.identifier == CameraColorReference.quickTimeIdentifier { return true }
        return (item.key as? String) == "com.bokki.colorreference" && item.keySpace == .quickTimeMetadata
    }
}
