import AVFoundation
import CoreMedia
import CoreVideo

/// Which Apple Log flavour a video declares.
enum LogKind: String, Sendable, Equatable {
    case appleLog
    /// Apple Log 2 (wide gamut). It gets the Apple Log conversion for now, which is only approximately right for its colours.
    case appleLog2
}

/// Finds Apple Log from the tag in a track's format description. Apple writes the log curve in its own extension
/// (`kCMFormatDescriptionExtension_LogTransferFunction`), apart from the normal transfer function key.
enum LogDetection {
    /// The tag strings the SDK constants hold, spelled out in case a file carries them as plain text.
    private static let appleLogNames: Set<String> = [kCVImageBufferLogTransferFunction_AppleLog as String, "com.apple.rec2020.apple-log"]
    private static let appleLog2Names: Set<String> = [kCVImageBufferLogTransferFunction_AppleLog2 as String, "com.apple.apple-wide-gamut.apple-log"]

    /// The Log flavour a video track declares in its format description, or nil. D-Log is never detected (no reliable tag).
    static func kind(of formatDescription: CMFormatDescription) -> LogKind? {
        let value = CMFormatDescriptionGetExtension(formatDescription, extensionKey: kCMFormatDescriptionExtension_LogTransferFunction)
        return kind(ofTransferFunction: value as? String)
    }

    /// The pure part: the log curve's name as a file writes it.
    static func kind(ofTransferFunction name: String?) -> LogKind? {
        guard let name else { return nil }
        if appleLogNames.contains(name) { return .appleLog }
        if appleLog2Names.contains(name) { return .appleLog2 }
        return nil
    }

    /// The Log flavour of the movie's picture (`VideoFilter.mainVideoTrack`, the track the export reads), or nil.
    static func kind(of asset: AVAsset) async -> LogKind? {
        guard let track = try? await VideoFilter.mainVideoTrack(asset),
              let descriptions = try? await track.load(.formatDescriptions) else { return nil }
        return kind(ofFormatDescriptions: descriptions)
    }

    /// A track may list more than one format (a clip that changed its encoding): the first one that names a Log curve decides.
    static func kind(ofFormatDescriptions descriptions: [CMFormatDescription]) -> LogKind? {
        for description in descriptions {
            if let found = kind(of: description) { return found }
        }
        return nil
    }

    static func conversion(for kind: LogKind) -> DLogConversion? {
        switch kind {
        case .appleLog, .appleLog2: return DLogConversion.appleLog
        }
    }
}
