@preconcurrency import AVFoundation
import BokkiEncoderCore
import CoreImage
import VideoToolbox

extension VideoFilter {
    /// What a source's format description says, in plain values, before any decision is made from it.
    struct SourceFacts: Sendable {
        var subType: FourCharCode?
        /// The tags as CoreMedia names them; nil when the file does not tag them.
        var primaries: String?
        var transfer: String?
        var matrix: String?
        var hvccDepth: Int?
        var hvccChroma: Int?
        var bitsPerComponent: Int?
        var isFullRange = false
        var masteringDisplay: Data?
        var contentLight: Data?
        var hasDolbyVisionAtom = false
        /// H.264 names its depth and chroma format in its header (avcC) for the High profiles.
        var avccDepth: Int?
        var avccChroma: Int?
        /// Two eyes in one track (MV-HEVC, as an iPhone or Vision Pro records spatial video). The reader decodes only the first.
        var isSpatial = false

        init(subType: FourCharCode? = nil, primaries: String? = nil, transfer: String? = nil, matrix: String? = nil,
             hvccDepth: Int? = nil, hvccChroma: Int? = nil, bitsPerComponent: Int? = nil, isFullRange: Bool = false,
             masteringDisplay: Data? = nil, contentLight: Data? = nil, hasDolbyVisionAtom: Bool = false,
             avccDepth: Int? = nil, avccChroma: Int? = nil, isSpatial: Bool = false) {
            self.subType = subType; self.primaries = primaries; self.transfer = transfer; self.matrix = matrix
            self.hvccDepth = hvccDepth; self.hvccChroma = hvccChroma; self.bitsPerComponent = bitsPerComponent
            self.isFullRange = isFullRange; self.masteringDisplay = masteringDisplay; self.contentLight = contentLight
            self.hasDolbyVisionAtom = hasDolbyVisionAtom
            self.avccDepth = avccDepth; self.avccChroma = avccChroma; self.isSpatial = isSpatial
        }

        init(_ description: CMFormatDescription?) {
            func extra(_ key: CFString) -> Any? {
                description.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: key) }
            }
            subType = description.map { CMFormatDescriptionGetMediaSubType($0) }
            primaries = extra(kCMFormatDescriptionExtension_ColorPrimaries) as? String
            transfer = extra(kCMFormatDescriptionExtension_TransferFunction) as? String
            matrix = extra(kCMFormatDescriptionExtension_YCbCrMatrix) as? String
            // HEVC names its depth and chroma format in its header (hvcC bytes 16 and 17).
            let atoms = extra(kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
            let header = atoms?["hvcC"] as? Data
            hvccChroma = header.flatMap { $0.count > 17 ? Int($0[$0.startIndex + 16] & 3) : nil }
            hvccDepth = header.flatMap { $0.count > 17 ? Int($0[$0.startIndex + 17] & 7) + 8 : nil }
            bitsPerComponent = extra(kCMFormatDescriptionExtension_BitsPerComponent) as? Int
            isFullRange = extra(kCMFormatDescriptionExtension_FullRangeVideo) as? Bool ?? false
            masteringDisplay = extra(kCMFormatDescriptionExtension_MasteringDisplayColorVolume) as? Data
            contentLight = extra(kCMFormatDescriptionExtension_ContentLightLevelInfo) as? Data
            hasDolbyVisionAtom = ["dvcC", "dvvC", "dvwC"].contains { atoms?[$0] != nil }
            let avc = (atoms?["avcC"] as? Data).map(CodecChoice.avcc)
            avccDepth = avc?.depth
            avccChroma = avc?.chroma
            // A spatial movie says it holds both eyes, or carries the multi-layer header (lhvC) and the eye box (vexu).
            let left = extra(kCMFormatDescriptionExtension_HasLeftStereoEyeView) as? Bool ?? false
            let right = extra(kCMFormatDescriptionExtension_HasRightStereoEyeView) as? Bool ?? false
            isSpatial = (left && right) || atoms?["lhvC"] != nil || atoms?["vexu"] != nil
        }
    }

    /// The colour tags of a file mapped to the ones the writer takes. Nil is "the file does not say".
    struct ColorTags: Equatable, Sendable {
        var primaries: String?
        var transfer: String?
        var matrix: String?

        init(primaries: String? = nil, transfer: String? = nil, matrix: String? = nil) {
            self.primaries = primaries; self.transfer = transfer; self.matrix = matrix
        }

        init(_ facts: SourceFacts) {
            func pick(_ value: String?, _ table: [(CFString, String)]) -> String? {
                guard let value else { return nil }
                return table.first { ($0.0 as String) == value }?.1
            }
            primaries = pick(facts.primaries, [
                (kCMFormatDescriptionColorPrimaries_ITU_R_2020, AVVideoColorPrimaries_ITU_R_2020),
                (kCMFormatDescriptionColorPrimaries_P3_D65, AVVideoColorPrimaries_P3_D65),
                (kCMFormatDescriptionColorPrimaries_ITU_R_709_2, AVVideoColorPrimaries_ITU_R_709_2),
                (kCMFormatDescriptionColorPrimaries_SMPTE_C, AVVideoColorPrimaries_SMPTE_C),
            ])
            transfer = pick(facts.transfer, [
                (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG, AVVideoTransferFunction_ITU_R_2100_HLG),
                (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ, AVVideoTransferFunction_SMPTE_ST_2084_PQ),
                (kCMFormatDescriptionTransferFunction_ITU_R_709_2, AVVideoTransferFunction_ITU_R_709_2),
                (kCMFormatDescriptionTransferFunction_sRGB, AVVideoTransferFunction_IEC_sRGB),
                // A plain gamma (2.2 in practice) has no tag of its own in the writer; sRGB is the nearest.
                (kCMFormatDescriptionTransferFunction_UseGamma, AVVideoTransferFunction_IEC_sRGB),
                (kCMFormatDescriptionTransferFunction_Linear, AVVideoTransferFunction_Linear),
            ])
            matrix = pick(facts.matrix, [
                (kCMFormatDescriptionYCbCrMatrix_ITU_R_2020, AVVideoYCbCrMatrix_ITU_R_2020),
                (kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2, AVVideoYCbCrMatrix_ITU_R_709_2),
                (kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4, AVVideoYCbCrMatrix_ITU_R_601_4),
            ])
        }

        /// All three tags present.
        var isComplete: Bool { primaries != nil && transfer != nil && matrix != nil }

        var isHDR: Bool { transfer == AVVideoTransferFunction_ITU_R_2100_HLG || transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ }

        /// Every tag filled in: what the file says, and for what it leaves out, BT.2020 for HDR and BT.709 otherwise.
        var resolved: (primaries: String, transfer: String, matrix: String) {
            (primaries ?? (isHDR ? AVVideoColorPrimaries_ITU_R_2020 : AVVideoColorPrimaries_ITU_R_709_2),
             transfer ?? AVVideoTransferFunction_ITU_R_709_2,
             matrix ?? (isHDR ? AVVideoYCbCrMatrix_ITU_R_2020 : AVVideoYCbCrMatrix_ITU_R_709_2))
        }
    }

    /// Which encoder a source is saved with, and at what depth. Pure.
    enum CodecChoice {
        static let proRes4444: Set<String> = ["ap4h", "ap4x"]
        static let proRes: Set<String> = ["apcn", "apcs", "apco", "apch", "ap4h", "ap4x", "aprn", "aprh"]
        static let dolbyVision: Set<String> = ["dvh1", "dvhe", "dav1", "dvav", "dva1"]
        static let deliveryCodecs: Set<String> = ["avc1", "avc3", "hvc1", "hev1"]

        static func name(_ code: FourCharCode?) -> String? {
            guard let code else { return nil }
            let bytes = [UInt8((code >> 24) & 0xFF), UInt8((code >> 16) & 0xFF), UInt8((code >> 8) & 0xFF), UInt8(code & 0xFF)]
            return String(bytes: bytes, encoding: .macOSRoman)
        }

        /// 1 = 4:2:0, 2 = 4:2:2, 3 = 4:4:4; nil when nothing says.
        static func chroma(_ facts: SourceFacts) -> Int? {
            if let name = name(facts.subType), proRes.contains(name) { return proRes4444.contains(name) ? 3 : 2 }
            return (facts.hvccChroma ?? facts.avccChroma).map { $0 == 0 ? 1 : $0 }
        }

        /// Depth and chroma format (0 = monochrome, 1 = 4:2:0, 2 = 4:2:2, 3 = 4:4:4) from an H.264 header (avcC). The High
        /// profiles carry both after the parameter sets; without them only the 4:2:2 and 4:4:4 profiles say their chroma.
        /// Nil for what the header does not say. Never reads past the data.
        static func avcc(_ header: Data) -> (depth: Int?, chroma: Int?) {
            let bytes = [UInt8](header)
            guard bytes.count >= 6 else { return (nil, nil) }
            let profile = bytes[1]
            let byProfile: (depth: Int?, chroma: Int?) = profile == 122 ? (nil, 2) : profile == 244 ? (nil, 3) : (nil, nil)
            var at = 6
            // The SPS count is the low 5 bits of byte 5; each set, and then each PPS, is a 2-byte length and its bytes.
            func skipSets(_ count: Int) -> Bool {
                for _ in 0..<count {
                    guard at + 2 <= bytes.count else { return false }
                    at += 2 + (Int(bytes[at]) << 8 | Int(bytes[at + 1]))
                }
                return at <= bytes.count
            }
            guard skipSets(Int(bytes[5] & 0x1F)), at < bytes.count else { return byProfile }
            let pps = Int(bytes[at])
            at += 1
            guard skipSets(pps), [100, 110, 122, 144].contains(profile), at + 3 <= bytes.count else { return byProfile }
            return (Int(bytes[at + 1] & 7) + 8, Int(bytes[at] & 3))
        }

        /// H.264 stays H.264 (8-bit); everything else (HEVC, ProRes, anything unknown) is saved as HEVC, in 10 bits when the
        /// source is ProRes, deeper than 8 bits, HDR, or 4:2:2 or 4:4:4 without a stated depth.
        static func decide(_ facts: SourceFacts) -> (codec: AVVideoCodecType, tenBit: Bool) {
            if facts.subType == kCMVideoCodecType_H264 { return (.h264, false) }
            let isProRes = name(facts.subType).map(proRes.contains) ?? false
            let depth = facts.hvccDepth ?? facts.bitsPerComponent
            let unknownDepth422 = depth == nil && (chroma(facts) ?? 1) >= 2
            let tenBit = isProRes || unknownDepth422 || EncoderProfile.needsTenBit(bitsPerComponent: depth, transferFunction: facts.transfer)
            return (.hevc, tenBit)
        }

        static func isDolbyVision(_ facts: SourceFacts) -> Bool {
            facts.hasDolbyVisionAtom || (name(facts.subType).map(dolbyVision.contains) ?? false)
        }

        /// H.264 and HEVC sources have a data rate that says what the picture needs; others (ProRes) do not.
        static func isDelivery(_ facts: SourceFacts) -> Bool {
            guard let name = name(facts.subType) else { return true }
            return deliveryCodecs.contains(name) || dolbyVision.contains(name)
        }
    }

    /// What the source's colour is, read from its file, and how to carry it through.
    struct SourceColor: Sendable {
        let isHDR: Bool
        let primaries: String
        let transfer: String
        let matrix: String
        /// What the file itself tags, with nothing filled in: used when the picture is passed through unretagged.
        let fileTags: ColorTags
        let codec: AVVideoCodecType
        let isTenBit: Bool
        let isFullRange: Bool
        let isDolbyVision: Bool
        let isDelivery: Bool
        /// 1 = 4:2:0, 2 = 4:2:2, 3 = 4:4:4; nil when the file does not say.
        let chroma: Int?
        /// HDR static metadata the encoder writes again: mastering display colour volume and content light level.
        let masteringDisplay: Data?
        let contentLight: Data?
        /// Both eyes in the source; the save keeps only the first.
        let isSpatial: Bool
        /// Said when the save is shallower than the source (H.264 stays 8-bit H.264); nil when nothing is lost.
        let depthWarning: String?

        init(_ description: CMFormatDescription?) { self.init(facts: SourceFacts(description)) }

        init(facts: SourceFacts) {
            let tags = ColorTags(facts)
            let resolved = tags.resolved
            fileTags = tags
            isHDR = tags.isHDR
            primaries = resolved.primaries
            transfer = resolved.transfer
            matrix = resolved.matrix
            let choice = CodecChoice.decide(facts)
            codec = choice.codec
            isTenBit = choice.tenBit
            isFullRange = facts.isFullRange
            isDolbyVision = CodecChoice.isDolbyVision(facts)
            isDelivery = CodecChoice.isDelivery(facts)
            chroma = CodecChoice.chroma(facts)
            masteringDisplay = facts.masteringDisplay
            contentLight = facts.contentLight
            isSpatial = facts.isSpatial
            depthWarning = Self.depthWarning(facts, isTenBit: choice.tenBit, isHDR: tags.isHDR)
        }

        /// An 8-bit save of a deeper source. Only H.264 does this (it stays H.264); an HDR H.264 file that does not say its
        /// depth is taken as deeper than 8 bits, since HDR in 8 bits is rare.
        static func depthWarning(_ facts: SourceFacts, isTenBit: Bool, isHDR: Bool) -> String? {
            guard !isTenBit, facts.subType == kCMVideoCodecType_H264 else { return nil }
            if let depth = facts.avccDepth ?? facts.bitsPerComponent {
                return depth > 8 ? "This \(depth)-bit H.264 video is saved as 8-bit." : nil
            }
            return isHDR ? "This HDR H.264 video is saved as 8-bit." : nil
        }

        /// What of the source does not survive the save, in words for the person.
        var warnings: [String] {
            var found: [String] = []
            if isSpatial { found.append("Spatial video is saved as a regular 2D video.") }
            if isDolbyVision { found.append("Dolby Vision was saved as standard HDR.") }
            if let depthWarning { found.append(depthWarning) }
            if let chroma, chroma >= 2 { found.append("The \(chroma == 2 ? "4:2:2" : "4:4:4") colour detail was reduced to 4:2:0.") }
            return found
        }

        var pixelFormat: OSType {
            if isTenBit { return isFullRange ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange }
            return isFullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }

        var space: CGColorSpace? {
            if transfer == AVVideoTransferFunction_ITU_R_2100_HLG { return CGColorSpace(name: CGColorSpace.itur_2100_HLG) }
            if transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ { return CGColorSpace(name: CGColorSpace.itur_2100_PQ) }
            if transfer == AVVideoTransferFunction_IEC_sRGB { return CGColorSpace(name: CGColorSpace.sRGB) }
            // The space a composition hands its frames in, so a saved file comes out the same as the preview.
            return primaries == AVVideoColorPrimaries_P3_D65 ? CGColorSpace(name: CGColorSpace.displayP3) : DLogConversion.videoRec709
        }

        var profileCodec: EncoderProfile.Codec { codec == .h264 ? .h264 : .hevc }

        private init(base: SourceColor, tags: ColorTags) {
            let resolved = tags.resolved
            fileTags = tags
            isHDR = false
            primaries = resolved.primaries
            transfer = resolved.transfer
            matrix = resolved.matrix
            codec = base.codec
            isTenBit = base.isTenBit
            isFullRange = base.isFullRange
            isDolbyVision = false
            isDelivery = base.isDelivery
            chroma = base.chroma
            masteringDisplay = nil
            contentLight = nil
            isSpatial = base.isSpatial
            depthWarning = base.depthWarning
        }

        /// The colour of a picture that a Log conversion has turned into normal colour: SDR Rec.709 in all three tags, with no
        /// HDR metadata and no Dolby Vision, whatever the Log source said (Apple Log is BT.2020 with its own curve). The depth,
        /// range, codec and chroma stay the source's.
        var convertedToRec709: SourceColor {
            SourceColor(base: self, tags: ColorTags(primaries: AVVideoColorPrimaries_ITU_R_709_2,
                                                     transfer: AVVideoTransferFunction_ITU_R_709_2,
                                                     matrix: AVVideoYCbCrMatrix_ITU_R_709_2))
        }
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

    /// The picture of a movie: its first enabled video track, else its first video track. The export, the player's start,
    /// the poster, the size, the Log check and the facts all read this one, so they never describe different tracks.
    static func mainVideoTrack(_ asset: AVAsset) async throws -> AVAssetTrack? {
        try await mainVideoTrack(among: asset.loadTracks(withMediaType: .video))
    }

    static func mainVideoTrack(among videos: [AVAssetTrack]) async -> AVAssetTrack? {
        var enabled: [Bool] = []
        for video in videos { enabled.append((try? await video.load(.isEnabled)) ?? false) }
        return mainTrackIndex(enabled: enabled).map { videos[$0] }
    }

    /// The pure choice: the first enabled one, else the first; nil when there is none.
    static func mainTrackIndex(enabled: [Bool]) -> Int? {
        enabled.firstIndex(of: true) ?? (enabled.isEmpty ? nil : 0)
    }

    /// Where the picture starts. A movie's video can begin after 0:00, and before that a composition draws black.
    static func firstFrameTime(_ asset: AVAsset) async -> CMTime {
        guard let track = try? await mainVideoTrack(asset), let segments = try? await track.load(.segments),
              let first = segments.first(where: { !$0.isEmpty }) else { return .zero }
        return first.timeMapping.target.start
    }

    /// Everything an export reads from the source before it starts.
    struct Plan: @unchecked Sendable {
        let asset: AVAsset
        let video: TrackSource
        /// Sound, timecode, timed metadata, text and captions, in the source's order.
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
        var duration: Double
        let movieTimeScale: CMTimeScale
        let mediaTimeScale: CMTimeScale
        var estimatedBytes: Int64
        let warnings: [String]
        /// When the movie was made, for a file whose own metadata does not say.
        let creationDate: Date?
        /// Where the source ends: the later of its picture's end and the movie's length, so a sound that runs on past the
        /// picture is not cut.
        var sourceEnd: CMTime = .invalid
        /// How long one frame of the picture lasts; invalid when the file does not say.
        var frameDuration: CMTime = .invalid
        /// The part that is read and written (a trim, 2026-12-01); nil for the whole movie.
        var timeRange: CMTimeRange?

        /// Seconds of the source where the written movie starts: 0, or the trim's start.
        var startSeconds: Double { timeRange.map { Plan.finiteSeconds($0.start.seconds) } ?? 0 }

        /// Reads and writes only `trim`: the length, the room it needs and the end of the written movie follow it.
        mutating func keep(_ trim: MovieTrim) {
            let range = trim.timeRange(timescale: movieTimeScale)
            let whole = duration
            timeRange = range
            duration = trim.length
            sourceEnd = range.end
            if whole > 0 { estimatedBytes = Int64(Double(estimatedBytes) * min(1, trim.length / whole)) }
        }

        /// The framing (2026-12-01): frames are written upright, framed, at `outputSize`, with no turn on the track.
        var framing: PictureGeometry?
        /// Sharpening, vignette and grain, on the finished frame.
        var finishing: PictureAdjust?
        /// Pre-baked NLE text, emoji, sticker, and handwriting overlays with per-segment start~end time ranges.
        var decor: VideoDecorCompositor?
        /// What the frames are before the resize: the framed size, or the stored size.
        var drawnSize: CGSize { framing == nil ? size : framing.map { $0.outputSize(VideoFilter.uprightSize(size, transform: transform), even: true) } ?? size }
        /// The turn the written track carries: none for framed frames (they are written upright).
        var writtenTransform: CGAffineTransform { framing == nil ? transform : .identity }
        /// Nothing about the picture changes: the frames can go through as they are.
        var drawsNothing: Bool { framing == nil && finishing == nil && decor == nil }

        /// The tracks other than the picture that go through untouched.
        static let carriedTypes: [AVMediaType] = [.audio, .timecode, .metadata, .text, .subtitle, .closedCaption]

        /// A length in seconds that is a real number: an indefinite or invalid time (NaN, infinity) and a negative one are 0.
        static func finiteSeconds(_ seconds: Double) -> Double { seconds.isFinite ? max(seconds, 0) : 0 }

        /// The later of the picture's end and the movie's length; a time that is not a real number is left out.
        static func sourceEnd(videoEnd: CMTime, movieLength: CMTime) -> CMTime {
            switch (videoEnd.isNumeric, movieLength.isNumeric) {
            case (true, true): return max(videoEnd, movieLength)
            case (true, false): return videoEnd
            case (false, true): return movieLength
            case (false, false): return .invalid
            }
        }

        /// The file's shortest frame time, else one over the frame rate in the track's own time scale; invalid when neither is known.
        static func frameDuration(minimum: CMTime, frameRate: Float, timescale: CMTimeScale) -> CMTime {
            if minimum.isNumeric, minimum > .zero { return minimum }
            guard frameRate.isFinite, frameRate > 0 else { return .invalid }
            let scale = timescale > 0 ? timescale : 600
            return CMTime(seconds: 1 / Double(frameRate), preferredTimescale: scale)
        }

        /// About how many frames a track holds; 0 when the rate or the length is not a real number (never a crash).
        static func frameCount(frameRate: Double, seconds: Double) -> Int {
            let frames = frameRate * seconds
            guard frames.isFinite, frames > 0, frames < Double(Int32.max) else { return 0 }
            return Int(frames.rounded())
        }

        /// About how many bytes a movie of `duration` seconds takes at the video rate and the sound's rate.
        static func estimatedBytes(bitRate: Int, audioRate: Double, duration: Double) -> Int64 {
            let bytes = (Double(bitRate) + audioRate) * duration / 8
            guard duration > 0, bytes.isFinite, bytes > 0 else { return 0 }
            return bytes >= Double(Int64.max) ? Int64.max : Int64(bytes)
        }

        /// `convertsToRec709`: a Log conversion is on the picture, so it comes out as SDR Rec.709 (`SourceColor.convertedToRec709`).
        static func make(asset: AVURLAsset, settings: ExportSettings, convertsToRec709: Bool = false, picture: PictureEdit? = nil) async throws -> Plan {
            let tracks = try await asset.load(.tracks)
            let videos = tracks.filter { $0.mediaType == .video }
            guard let track = await mainVideoTrack(among: videos) else { throw CocoaError(.fileReadCorruptFile) }
            var warnings = videos.filter { $0.trackID != track.trackID }.map { "Video track \($0.trackID) was left out." }

            let (size, transform, rate, frameRate) = try await track.load(.naturalSize, .preferredTransform, .estimatedDataRate, .nominalFrameRate)
            let (formats, segments, range, timescale) = try await track.load(.formatDescriptions, .segments, .timeRange, .naturalTimeScale)
            let minFrameDuration = (try? await track.load(.minFrameDuration)) ?? .invalid
            let sourceColor = SourceColor(formats.first)
            let color = convertsToRec709 ? sourceColor.convertedToRec709 : sourceColor
            let firstFrame = segments.first { !$0.isEmpty }?.timeMapping.target.start ?? .zero
            let assetDuration = try await asset.load(.duration)
            let duration = finiteSeconds(assetDuration.seconds)

            var others: [TrackSource] = []
            for other in tracks where Self.carriedTypes.contains(other.mediaType) {
                others.append(try await TrackSource(other))
            }
            let audioRate = others.filter { $0.mediaType == .audio }.reduce(0.0) { $0 + Double($1.dataRate) }
            let framing = picture.flatMap { $0.geometry.isIdentity ? nil : $0.geometry }
            // A framed movie is resized from its framed, upright size.
            let outputSize = framing.map { settings.outputSize(source: $0.outputSize(VideoFilter.uprightSize(size, transform: transform), even: true)) }
                ?? settings.outputSize(source: size, transform: transform)
            let bitRate = settings.videoBitrate(sourceSize: size, outputSize: outputSize, sourceBitrate: Double(rate),
                                                frameRate: Double(frameRate), duration: duration, audioBitrate: audioRate,
                                                sourceIsDelivery: color.isDelivery)
            warnings += color.warnings
            if !settings.targetIsReachable(duration: duration, audioBitrate: audioRate) {
                warnings.append("The target size is too small for this video's sound; the file will be larger.")
            }
            let creationDate = try? await asset.load(.creationDate)?.load(.dateValue)
            let frames = frameCount(frameRate: Double(frameRate), seconds: range.duration.seconds)
            let bytes = estimatedBytes(bitRate: bitRate, audioRate: audioRate, duration: duration)
            var plan = Plan(asset: asset, video: try await TrackSource(track), others: others,
                        trackGroups: try await asset.load(.trackGroups).map { $0.trackIDs.map(\.int32Value) },
                        metadata: try await asset.load(.metadata), size: size, outputSize: outputSize, transform: transform,
                        settings: settings, bitRate: bitRate, frameRate: frameRate, frameCount: frames, color: color,
                        firstFrame: firstFrame, duration: duration,
                        movieTimeScale: assetDuration.timescale > 0 ? assetDuration.timescale : 0,
                        mediaTimeScale: timescale > 0 ? timescale : 0, estimatedBytes: bytes, warnings: warnings,
                        creationDate: creationDate ?? nil,
                        sourceEnd: sourceEnd(videoEnd: range.end, movieLength: assetDuration),
                        frameDuration: frameDuration(minimum: minFrameDuration, frameRate: frameRate, timescale: timescale))
            plan.framing = framing
            plan.finishing = picture.flatMap { $0.adjust.finishIsEmpty ? nil : $0.adjust }
            return plan
        }
    }
}
