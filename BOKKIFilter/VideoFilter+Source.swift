@preconcurrency import AVFoundation
import BokkiEncoderCore
import CoreImage
import VideoToolbox

extension VideoFilter {
    /// What the source's colour is, read from its file, and how to carry it through.
    struct SourceColor: Sendable {
        let isHDR: Bool
        let primaries: String
        let transfer: String
        let matrix: String
        let codec: AVVideoCodecType
        let isTenBit: Bool
        let isFullRange: Bool
        /// HDR static metadata the encoder writes again: mastering display colour volume and content light level.
        let masteringDisplay: Data?
        let contentLight: Data?

        init(_ description: CMFormatDescription?) {
            func extra(_ key: CFString) -> Any? {
                description.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: key) }
            }
            func value(_ key: CFString) -> String? { extra(key) as? String }
            let source = value(kCMFormatDescriptionExtension_TransferFunction)
            let hlg = source == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
            let pq = source == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
            isHDR = hlg || pq
            transfer = hlg ? AVVideoTransferFunction_ITU_R_2100_HLG : pq ? AVVideoTransferFunction_SMPTE_ST_2084_PQ
                : AVVideoTransferFunction_ITU_R_709_2
            let wanted = value(kCMFormatDescriptionExtension_ColorPrimaries)
            primaries = wanted == (kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String) || isHDR ? AVVideoColorPrimaries_ITU_R_2020
                : wanted == (kCMFormatDescriptionColorPrimaries_P3_D65 as String) ? AVVideoColorPrimaries_P3_D65
                : AVVideoColorPrimaries_ITU_R_709_2
            let table = value(kCMFormatDescriptionExtension_YCbCrMatrix)
            matrix = table == (kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 as String) || isHDR ? AVVideoYCbCrMatrix_ITU_R_2020
                : table == (kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4 as String) ? AVVideoYCbCrMatrix_ITU_R_601_4
                : AVVideoYCbCrMatrix_ITU_R_709_2
            let type = description.map { CMFormatDescriptionGetMediaSubType($0) }
            codec = type == kCMVideoCodecType_H264 ? .h264 : .hevc
            // HEVC names its depth in its header; D-Log is 10-bit without being tagged HDR. The H.264 encoder is 8-bit only.
            let atoms = extra(kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
            let header = atoms?["hvcC"] as? Data
            let depth = header.flatMap { $0.count > 17 ? Int($0[$0.startIndex + 17] & 7) + 8 : nil }
                ?? (extra(kCMFormatDescriptionExtension_BitsPerComponent) as? Int)
            isTenBit = codec == .hevc && EncoderProfile.needsTenBit(bitsPerComponent: depth, transferFunction: source)
            isFullRange = extra(kCMFormatDescriptionExtension_FullRangeVideo) as? Bool ?? false
            masteringDisplay = extra(kCMFormatDescriptionExtension_MasteringDisplayColorVolume) as? Data
            contentLight = extra(kCMFormatDescriptionExtension_ContentLightLevelInfo) as? Data
        }

        var pixelFormat: OSType {
            if isTenBit { return isFullRange ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange }
            return isFullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }

        var space: CGColorSpace? {
            if transfer == AVVideoTransferFunction_ITU_R_2100_HLG { return CGColorSpace(name: CGColorSpace.itur_2100_HLG) }
            if transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ { return CGColorSpace(name: CGColorSpace.itur_2100_PQ) }
            // The space a composition hands its frames in, so a saved file comes out the same as the preview.
            return primaries == AVVideoColorPrimaries_P3_D65 ? CGColorSpace(name: CGColorSpace.displayP3) : DLogConversion.videoRec709
        }

        var profileCodec: EncoderProfile.Codec { codec == .h264 ? .h264 : .hevc }
    }

    /// One track and what a player needs to treat it as the source did.
    struct TrackSource: @unchecked Sendable {
        struct Association: Sendable {
            let type: String
            let ids: [CMPersistentTrackID]
        }

        let track: AVAssetTrack
        let hint: CMFormatDescription?
        let language: String?
        let languageTag: String?
        let metadata: [AVMetadataItem]
        let isEnabled: Bool
        let associations: [Association]
        let dataRate: Float

        var id: CMPersistentTrackID { track.trackID }
        var mediaType: AVMediaType { track.mediaType }

        init(_ track: AVAssetTrack) async throws {
            self.track = track
            let (formats, language, languageTag, trackMetadata, isEnabled) = try await track.load(
                .formatDescriptions, .languageCode, .extendedLanguageTag, .metadata, .isEnabled)
            hint = formats.first
            self.language = language
            self.languageTag = languageTag
            metadata = trackMetadata
            self.isEnabled = isEnabled
            dataRate = (try? await track.load(.estimatedDataRate)) ?? 0
            var found: [Association] = []
            for type in (try? await track.load(.availableTrackAssociationTypes)) ?? [] {
                let ids = (try? await track.loadAssociatedTracks(ofType: type))?.map(\.trackID) ?? []
                if !ids.isEmpty { found.append(Association(type: type.rawValue, ids: ids)) }
            }
            associations = found
        }
    }

    /// Everything an export reads from the source before it starts.
    struct Plan: @unchecked Sendable {
        let asset: AVAsset
        let video: TrackSource
        /// Sound, timecode and timed metadata, in the source's order.
        let others: [TrackSource]
        let trackGroups: [[CMPersistentTrackID]]
        let metadata: [AVMetadataItem]
        let size: CGSize
        let outputSize: CGSize
        let transform: CGAffineTransform
        let settings: ExportSettings
        let bitRate: Int
        let frameRate: Float
        let frameCount: Int
        let color: SourceColor
        let firstFrame: CMTime
        let duration: Double
        let movieTimeScale: CMTimeScale
        let mediaTimeScale: CMTimeScale
        let estimatedBytes: Int64
        let warnings: [String]

        static func make(asset: AVURLAsset, settings: ExportSettings) async throws -> Plan {
            let tracks = try await asset.load(.tracks)
            let videos = tracks.filter { $0.mediaType == .video }
            var chosen: AVAssetTrack?
            for candidate in videos where chosen == nil {
                if try await candidate.load(.isEnabled) { chosen = candidate }
            }
            guard let track = chosen ?? videos.first else { throw CocoaError(.fileReadCorruptFile) }
            var warnings = videos.filter { $0.trackID != track.trackID }.map { "Video track \($0.trackID) was left out." }

            let (size, transform, rate, frameRate) = try await track.load(.naturalSize, .preferredTransform, .estimatedDataRate, .nominalFrameRate)
            let (formats, segments, range, timescale) = try await track.load(.formatDescriptions, .segments, .timeRange, .naturalTimeScale)
            let color = SourceColor(formats.first)
            let firstFrame = segments.first { !$0.isEmpty }?.timeMapping.target.start ?? .zero
            let assetDuration = try await asset.load(.duration)
            let duration = assetDuration.seconds

            var others: [TrackSource] = []
            for other in tracks where [.audio, .timecode, .metadata].contains(other.mediaType) {
                others.append(try await TrackSource(other))
            }
            let audioRate = others.filter { $0.mediaType == .audio }.reduce(0.0) { $0 + Double($1.dataRate) }
            let outputSize = settings.outputSize(source: size, transform: transform)
            let bitRate = settings.videoBitrate(sourceSize: size, outputSize: outputSize, sourceBitrate: Double(rate),
                                                frameRate: Double(frameRate), duration: duration, audioBitrate: audioRate)
            let frames = Int((Double(frameRate) * range.duration.seconds).rounded())
            let bytes = duration > 0 ? Int64((Double(bitRate) + audioRate) * duration / 8) : 0
            return Plan(asset: asset, video: try await TrackSource(track), others: others,
                        trackGroups: try await asset.load(.trackGroups).map { $0.trackIDs.map(\.int32Value) },
                        metadata: try await asset.load(.metadata), size: size, outputSize: outputSize, transform: transform,
                        settings: settings, bitRate: bitRate, frameRate: frameRate, frameCount: frames, color: color,
                        firstFrame: firstFrame, duration: duration,
                        movieTimeScale: assetDuration.timescale > 0 ? assetDuration.timescale : 0,
                        mediaTimeScale: timescale > 0 ? timescale : 0, estimatedBytes: bytes, warnings: warnings)
        }
    }
}
