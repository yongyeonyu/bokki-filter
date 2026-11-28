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
        /// A size the person chose (a preset or a target): the encoder is also given a ceiling to stay under.
        var capsRate = false
    }

    /// Encoder settings from the richest to the plainest. The first one the writer accepts is used, so a device or
    /// simulator that refuses a key still saves the movie.
    static func videoSettingsLadder(_ plan: Plan, retag: Bool = true) -> [[String: Any]] {
        videoSettingsLadder(EncodeSpec(bitRate: plan.bitRate, frameRate: plan.frameRate, frameCount: plan.frameCount,
                                       outputSize: plan.outputSize, color: plan.color, retag: retag,
                                       capsRate: plan.settings.videoSize != .source))
    }

    /// How far above the average a chosen size may go in any one second. A phone's encoder takes the average only as an aim
    /// (about twice the rate on very noisy pictures, iPhone 11 Pro); a tighter ceiling (1.2) also shrank quiet pictures.
    static let rateCeiling = 1.5

    /// `kVTCompressionPropertyKey_DataRateLimits`: this many bytes at most in every window of this many seconds.
    static func rateLimits(bitRate: Int) -> [NSNumber] {
        [NSNumber(value: Int(Double(bitRate) / 8 * rateCeiling)), NSNumber(value: 1.0)]
    }

    static func videoSettingsLadder(_ plan: EncodeSpec) -> [[String: Any]] {
        func colorProperties() -> [String: Any]? {
            if plan.retag || plan.color.fileTags.isComplete {
                let tags = plan.retag ? (plan.color.primaries, plan.color.transfer, plan.color.matrix) : plan.color.fileTags.resolved
                return [AVVideoColorPrimariesKey: tags.0, AVVideoTransferFunctionKey: tags.1, AVVideoYCbCrMatrixKey: tags.2]
            }
            return nil
        }
        func settings(hints: Bool, hdr: Bool, profile: Bool, cap: Bool = false) -> [String: Any] {
            var compression: [String: Any] = [AVVideoAverageBitRateKey: plan.bitRate]
            if plan.frameRate > 0 { compression[AVVideoExpectedSourceFrameRateKey] = plan.frameRate }
            if profile {
                compression[AVVideoAllowFrameReorderingKey] = false
                compression[AVVideoProfileLevelKey] = EncoderProfile.profileLevel(codec: plan.color.profileCodec, tenBit: plan.color.isTenBit)
            }
            if hints { EncoderPerformanceHints.apply(to: &compression, sourceFrameCount: plan.frameCount) }
            if cap { compression[kVTCompressionPropertyKey_DataRateLimits as String] = rateLimits(bitRate: plan.bitRate) }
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
        let ladder = [settings(hints: true, hdr: true, profile: true), settings(hints: false, hdr: true, profile: true),
                      settings(hints: false, hdr: false, profile: true), settings(hints: false, hdr: false, profile: false)]
        // The ceiling is a step of its own in front, so an encoder that refuses it still gets everything else.
        return plan.capsRate ? [settings(hints: true, hdr: true, profile: true, cap: true)] + ladder : ladder
    }
}
