@preconcurrency import AVFoundation
import BokkiEncoderCore
import CoreImage
import VideoToolbox

extension VideoFilter {
    /// What the encoder settings are made from; plain values, so the ladder can be tested without a movie.
    struct EncodeSpec: Sendable {
        let bitRate: Int
        let frameRate: Float
        let frameCount: Int
        let outputSize: CGSize
        let color: SourceColor
        /// False when the picture goes through unchanged: the file's own colour tags are kept as they are, never filled in.
        let retag: Bool
    }

    /// Encoder settings from the richest to the plainest. The first one the writer accepts is used, so a device or
    /// simulator that refuses a key still saves the movie.
    static func videoSettingsLadder(_ plan: Plan, retag: Bool = true) -> [[String: Any]] {
        videoSettingsLadder(EncodeSpec(bitRate: plan.bitRate, frameRate: plan.frameRate, frameCount: plan.frameCount,
                                       outputSize: plan.outputSize, color: plan.color, retag: retag))
    }

    static func videoSettingsLadder(_ plan: EncodeSpec) -> [[String: Any]] {
        func colorProperties() -> [String: Any]? {
            if plan.retag || plan.color.fileTags.isComplete {
                let tags = plan.retag ? (plan.color.primaries, plan.color.transfer, plan.color.matrix) : plan.color.fileTags.resolved
                return [AVVideoColorPrimariesKey: tags.0, AVVideoTransferFunctionKey: tags.1, AVVideoYCbCrMatrixKey: tags.2]
            }
            return nil
        }
        func settings(hints: Bool, hdr: Bool, profile: Bool) -> [String: Any] {
            var compression: [String: Any] = [AVVideoAverageBitRateKey: plan.bitRate]
            if plan.frameRate > 0 { compression[AVVideoExpectedSourceFrameRateKey] = plan.frameRate }
            if profile {
                compression[AVVideoAllowFrameReorderingKey] = false
                compression[AVVideoProfileLevelKey] = EncoderProfile.profileLevel(codec: plan.color.profileCodec, tenBit: plan.color.isTenBit)
            }
            if hints { EncoderPerformanceHints.apply(to: &compression, sourceFrameCount: plan.frameCount) }
            if hdr {
                if let data = plan.color.masteringDisplay { compression[kVTCompressionPropertyKey_MasteringDisplayColorVolume as String] = data }
                if let data = plan.color.contentLight { compression[kVTCompressionPropertyKey_ContentLightLevelInfo as String] = data }
            }
            var result: [String: Any] = [
                AVVideoCodecKey: plan.color.codec,
                AVVideoWidthKey: Int(plan.outputSize.width),
                AVVideoHeightKey: Int(plan.outputSize.height),
                AVVideoCompressionPropertiesKey: compression,
            ]
            if let color = colorProperties() { result[AVVideoColorPropertiesKey] = color }
            return result
        }
        return [settings(hints: true, hdr: true, profile: true), settings(hints: false, hdr: true, profile: true),
                settings(hints: false, hdr: false, profile: true), settings(hints: false, hdr: false, profile: false)]
    }
}
