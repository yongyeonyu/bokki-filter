import CoreGraphics
import Foundation

/// What an export did, in plain values: what the file is now and what was carried or left alone.
/// Filled by the photo and movie exports, carried up through the batch, and put into words by `summary`.
struct ExportFacts: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case photo, video }

    var kind: Kind
    /// The codec of a movie ("HEVC", "H.264") or the format of a photo ("HEIC", "JPEG").
    var format: String
    /// Bits per colour component of the file that was made: 8 or 10 (a passed-through source keeps its own).
    var bitDepth: Int
    var isHDR: Bool
    /// Pixel size of the file that was made, as it plays or opens (turned upright).
    var size: CGSize
    /// Movies only.
    var duration: Double?
    /// The source had sound and it was carried without re-encoding.
    var audioCopied: Bool
    /// The file was passed through untouched.
    var isOriginal: Bool
    /// Wall time of the export.
    var seconds: Double
    var sourceBytes: Int64?
    var outputBytes: Int64?
    var warnings: [String]

    init(kind: Kind, format: String, bitDepth: Int = 8, isHDR: Bool = false, size: CGSize = .zero, duration: Double? = nil,
         audioCopied: Bool = false, isOriginal: Bool = false, seconds: Double = 0, sourceBytes: Int64? = nil,
         outputBytes: Int64? = nil, warnings: [String] = []) {
        self.kind = kind; self.format = format; self.bitDepth = bitDepth; self.isHDR = isHDR; self.size = size
        self.duration = duration; self.audioCopied = audioCopied; self.isOriginal = isOriginal; self.seconds = seconds
        self.sourceBytes = sourceBytes; self.outputBytes = outputBytes; self.warnings = warnings
    }

    // MARK: Words

    /// Savings smaller than this are not worth a line.
    static let smallestSavingWorthSaying: Int64 = 1_000_000

    /// One short line about one export, e.g. "Audio copied · 10-bit HEVC · 42 s" or "10-bit HEIC · HDR kept".
    /// Never claims the picture is exact or lossless: a re-encoded movie is a new encode.
    static func summary(_ facts: ExportFacts) -> String {
        if facts.isOriginal { return "Original file, untouched" }
        var parts: [String] = []
        if facts.kind == .video, facts.audioCopied { parts.append("Audio copied") }
        let name = facts.format.isEmpty ? (facts.kind == .video ? "Video" : "Photo") : facts.format
        parts.append("\(facts.bitDepth)-bit \(name)")
        if facts.kind == .photo, facts.isHDR { parts.append("HDR kept") }
        if facts.kind == .video, facts.seconds >= 1 { parts.append("\(Int(facts.seconds.rounded())) s") }
        return parts.joined(separator: " · ")
    }

    /// One line about a whole batch, e.g. "12 items · 1.2 GB smaller"; nil when there is nothing useful to say
    /// (a single item, or outputs that are not clearly smaller than their sources).
    static func summary(_ all: [ExportFacts]) -> String? {
        guard all.count > 1 else { return nil }
        let saved = savedBytes(all)
        guard saved >= smallestSavingWorthSaying else { return nil }
        return "\(all.count) items · \(ByteCountFormatter.string(fromByteCount: saved, countStyle: .file)) smaller"
    }

    /// Source bytes minus output bytes over the items that were re-made and have both sizes (never negative).
    static func savedBytes(_ all: [ExportFacts]) -> Int64 {
        let total = all.reduce(into: Int64(0)) { sum, facts in
            guard !facts.isOriginal, let source = facts.sourceBytes, let output = facts.outputBytes else { return }
            sum += source - output
        }
        return max(total, 0)
    }

    // MARK: Building

    /// The size a movie plays at: the stored frame size turned by the track's transform (a portrait movie is stored sideways).
    static func uprightSize(_ stored: CGSize, transform: CGAffineTransform) -> CGSize {
        ExportSettings.isQuarterTurn(transform) ? CGSize(width: stored.height, height: stored.width) : stored
    }

    /// Size of a file in bytes, nil when it cannot be read.
    static func fileSize(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
    }

    /// How a photo format is named for the person.
    static func photoName(_ format: FilterEngine.PhotoFormat) -> String {
        switch format {
        case .heic: "HEIC"
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .tiff: "TIFF"
        case .dng: "DNG"
        case .raw: "RAW"
        case .other: "Photo"
        }
    }

    /// What a re-encoded photo is written as: JPEG stays 8-bit SDR JPEG, everything else is HEIC, in 10 bits when the
    /// source is deeper than 8 bits or HDR.
    static func encodedPhoto(format: FilterEngine.PhotoFormat, isDeep: Bool, isHDR: Bool) -> (name: String, bitDepth: Int, isHDR: Bool) {
        if format == .jpeg { return ("JPEG", 8, false) }
        let deep = isDeep || isHDR
        return ("HEIC", deep ? 10 : 8, isHDR)
    }

    /// The name of a movie codec from its four-character code; "Video" when it is not one the app names.
    static func videoCodecName(_ code: String?) -> String {
        guard let code else { return "Video" }
        if ["avc1", "avc3"].contains(code) { return "H.264" }
        if ["hvc1", "hev1"].contains(code) { return "HEVC" }
        if ["dvh1", "dvhe"].contains(code) { return "Dolby Vision" }
        if VideoFilter.CodecChoice.proRes.contains(code) { return "ProRes" }
        return "Video"
    }
}
