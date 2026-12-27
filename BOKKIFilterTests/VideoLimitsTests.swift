@preconcurrency import AVFoundation
import VideoToolbox
import CoreGraphics
import CoreMedia
import Foundation
import Testing
@testable import BOKKIFilter

/// The pure decisions of the video export: bit rate, depth, colour tags, size of the pipeline, target size, bars.
struct VideoLimitsTests {
    typealias Facts = VideoFilter.SourceFacts

    private func code(_ text: String) -> FourCharCode { text.utf8.reduce(0) { ($0 << 8) | FourCharCode($1) } }
    private let uhd = CGSize(width: 3840, height: 2160)

    // MARK: Codec and depth

    @Test func proResIsTenBitHEVCInEveryFlavour() {
        for name in ["apcn", "apcs", "apco", "apch", "ap4h", "ap4x", "aprn", "aprh"] {
            let color = VideoFilter.SourceColor(facts: Facts(subType: code(name)))
            #expect(color.codec == .hevc && color.isTenBit, "\(name)")
            #expect(!color.isDelivery)
            #expect(color.chroma == (name.hasPrefix("ap4") ? 3 : 2))
            #expect(color.warnings.count == 1)
        }
    }

    @Test func h264StaysEightBitAndHEVCReadsItsHeader() {
        let h264 = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_H264, hvccDepth: 10))
        #expect(h264.codec == .h264 && !h264.isTenBit && h264.isDelivery)
        let ten = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hvccDepth: 10, hvccChroma: 1))
        #expect(ten.codec == .hevc && ten.isTenBit && ten.warnings.isEmpty)
        let eight = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hvccDepth: 8, hvccChroma: 1))
        #expect(!eight.isTenBit)
    }

    @Test func unknownDepthWith422Or444IsTenBit() {
        let a = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hvccChroma: 2))
        #expect(a.isTenBit && a.warnings.count == 1)
        let b = VideoFilter.SourceColor(facts: Facts(subType: code("zzzz")))
        #expect(b.codec == .hevc && !b.isTenBit)
        let hlg = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, transfer: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String))
        #expect(hlg.isTenBit && hlg.isHDR)
    }

    @Test func dolbyVisionIsNamedInAWarning() {
        let byType = VideoFilter.SourceColor(facts: Facts(subType: code("dvh1"), hvccDepth: 10, hvccChroma: 1))
        #expect(byType.isDolbyVision && byType.isDelivery && byType.warnings.contains { $0.contains("Dolby Vision") })
        let byAtom = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hasDolbyVisionAtom: true))
        #expect(byAtom.isDolbyVision)
        #expect(!VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC)).isDolbyVision)
    }

    private func description(_ codec: CMVideoCodecType, _ extensions: [String: Any]) throws -> CMFormatDescription {
        var made: CMFormatDescription?
        CMVideoFormatDescriptionCreate(allocator: nil, codecType: codec, width: 64, height: 64,
                                       extensions: extensions as CFDictionary, formatDescriptionOut: &made)
        return try #require(made)
    }

    private let spatialWarning = "Spatial video is saved as a regular 2D video."

    @Test func spatialVideoIsFoundAndNamedInAWarning() throws {
        let color = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hvccDepth: 10, hvccChroma: 1, isSpatial: true))
        #expect(color.warnings == [spatialWarning])
        #expect(color.convertedToRec709.warnings == [spatialWarning], "a Log conversion still keeps only one eye")
        let eyes = try description(kCMVideoCodecType_HEVC, [
            kCMFormatDescriptionExtension_HasLeftStereoEyeView as String: true,
            kCMFormatDescriptionExtension_HasRightStereoEyeView as String: true,
        ])
        #expect(VideoFilter.SourceFacts(eyes).isSpatial)
        let layered = try description(kCMVideoCodecType_HEVC, [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String: ["lhvC": Data([1, 2, 3])],
        ])
        #expect(VideoFilter.SourceFacts(layered).isSpatial)
        let oneEye = try description(kCMVideoCodecType_HEVC, [kCMFormatDescriptionExtension_HasLeftStereoEyeView as String: true])
        #expect(!VideoFilter.SourceFacts(oneEye).isSpatial)
        #expect(!VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC)).warnings.contains(spatialWarning))
    }

    /// An avcC header: one SPS and one PPS, then the High profiles' chroma and depth bytes when `tail` is given.
    private func avcc(profile: UInt8, chroma: UInt8? = nil, depth: UInt8? = nil) -> Data {
        var bytes: [UInt8] = [1, profile, 0, 40, 0xFF, 0xE1, 0, 4, 0x67, profile, 0, 40, 1, 0, 2, 0x68, 0xCE]
        if let chroma, let depth { bytes += [0xFC | chroma, 0xF8 | (depth - 8), 0xF8 | (depth - 8), 0] }
        return Data(bytes)
    }

    @Test func anH264HeaderSaysItsDepthAndChroma() {
        let high10 = VideoFilter.CodecChoice.avcc(avcc(profile: 110, chroma: 1, depth: 10))
        #expect(high10.depth == 10 && high10.chroma == 1)
        let high422 = VideoFilter.CodecChoice.avcc(avcc(profile: 122, chroma: 2, depth: 10))
        #expect(high422.depth == 10 && high422.chroma == 2)
        let high8 = VideoFilter.CodecChoice.avcc(avcc(profile: 100, chroma: 1, depth: 8))
        #expect(high8.depth == 8 && high8.chroma == 1)
        // Without the tail only the 4:2:2 and 4:4:4 profiles say anything.
        #expect(VideoFilter.CodecChoice.avcc(avcc(profile: 122)).chroma == 2)
        #expect(VideoFilter.CodecChoice.avcc(avcc(profile: 122)).depth == nil)
        #expect(VideoFilter.CodecChoice.avcc(avcc(profile: 77)).chroma == nil)
        // Short or lying headers are read no further than they go.
        #expect(VideoFilter.CodecChoice.avcc(Data([1, 100])).depth == nil)
        #expect(VideoFilter.CodecChoice.avcc(Data([1, 100, 0, 40, 0xFF, 0xE1, 0xFF, 0xFF, 1])).depth == nil)
        #expect(VideoFilter.CodecChoice.avcc(Data()).chroma == nil)
    }

    @Test func aDeeperOr422H264StaysH264AndSaysWhatIsLost() throws {
        let ten = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_H264, avccDepth: 10, avccChroma: 1))
        #expect(ten.codec == .h264 && !ten.isTenBit)
        #expect(ten.warnings == ["This 10-bit H.264 video is saved as 8-bit."])
        let eight = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_H264, avccDepth: 8, avccChroma: 1))
        #expect(eight.warnings.isEmpty)
        let byComponent = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_H264, bitsPerComponent: 10))
        #expect(byComponent.warnings == ["This 10-bit H.264 video is saved as 8-bit."])
        let hlg = VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_H264,
                                                      transfer: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String))
        #expect(hlg.warnings == ["This HDR H.264 video is saved as 8-bit."])
        #expect(hlg.convertedToRec709.warnings == ["This HDR H.264 video is saved as 8-bit."])
        // HEVC keeps its depth: nothing to say.
        #expect(VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, hvccDepth: 10, hvccChroma: 1)).warnings.isEmpty)
        // 4:2:2 read from the H.264 header in a real format description.
        let atoms = [kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String: ["avcC": avcc(profile: 122, chroma: 2, depth: 10)]]
        let color = VideoFilter.SourceColor(try description(kCMVideoCodecType_H264, atoms))
        #expect(color.chroma == 2 && color.codec == .h264)
        #expect(color.warnings.contains("The 4:2:2 colour detail was reduced to 4:2:0."))
        #expect(color.warnings.contains("This 10-bit H.264 video is saved as 8-bit."))
    }

    @Test func theEnabledVideoTrackIsThePicture() {
        #expect(VideoFilter.mainTrackIndex(enabled: []) == nil)
        #expect(VideoFilter.mainTrackIndex(enabled: [false, false]) == 0)
        #expect(VideoFilter.mainTrackIndex(enabled: [false, true, true]) == 1)
        #expect(VideoFilter.mainTrackIndex(enabled: [true, false]) == 0)
    }

    // MARK: Pipes

    @Test func normalCompletionReleasesCallbacksWithoutCancelling() {
        let pipes = VideoFilter.Pipes()
        weak var retained: Counter?
        do {
            let captured = Counter()
            retained = captured
            pipes.onStop { captured.bump() }
        }
        #expect(retained != nil)
        pipes.releaseStops()
        #expect(retained == nil)
    }

    @Test func stoppingThePipesEndsEachOnceAndOnlyWhenTheWriterFailedOrWasCancelled() {
        let pipes = VideoFilter.Pipes()
        let ended = Counter()
        for _ in 0..<2 {
            pipes.group.enter()
            nonisolated(unsafe) var finished = false
            let queue = DispatchQueue(label: "test.pipe")
            pipes.onStop {
                queue.async {
                    guard !finished else { return }
                    finished = true
                    ended.bump()
                    pipes.group.leave()
                }
            }
        }
        pipes.stopAll()
        pipes.stopAll()
        #expect(pipes.group.wait(timeout: .now() + 2) == .success, "every pipe ended, so the export stops waiting")
        #expect(ended.value == 2)
        #expect(VideoFilter.Pipes.shouldStop(writer: .failed, cancelled: false))
        #expect(VideoFilter.Pipes.shouldStop(writer: .writing, cancelled: true))
        #expect(!VideoFilter.Pipes.shouldStop(writer: .writing, cancelled: false))
        #expect(!VideoFilter.Pipes.shouldStop(writer: .completed, cancelled: false))
    }

    // MARK: Bit rate

    private func rate(_ settings: ExportSettings = ExportSettings(), source: Double, delivery: Bool, size: CGSize? = nil) -> Int {
        settings.videoBitrate(sourceSize: uhd, outputSize: size ?? uhd, sourceBitrate: source, frameRate: 30, duration: 10,
                              audioBitrate: 0, sourceIsDelivery: delivery)
    }

    @Test func proResRateComesFromBitsPerPixelNotTheSource() {
        let expected = Int((3840.0 * 2160 * 30 * VideoLimits.intermediateBitsPerPixel).rounded())
        #expect(rate(source: 700_000_000, delivery: false) == expected)
        #expect(rate(source: 0, delivery: false) == expected)
        #expect(expected < VideoLimits.hevcBitrateCeiling)
    }

    @Test func deliveryRatesKeepTheSourceUpToTheCeiling() {
        #expect(rate(source: 60_000_000, delivery: true) == 60_000_000)
        #expect(rate(source: 700_000_000, delivery: true) == VideoLimits.hevcBitrateCeiling)
        // A smaller size scales the rate by pixels, inside the bounds.
        #expect(rate(source: 60_000_000, delivery: true, size: CGSize(width: 1920, height: 1080)) == 15_000_000)
    }

    // MARK: Target size

    @Test func aTargetBelowTheSoundIsFlaggedUnreachable() {
        let tiny = ExportSettings(videoSize: .targetMegabytes(1))
        #expect(!tiny.targetIsReachable(duration: 600, audioBitrate: 256_000))
        #expect(ExportSettings(videoSize: .targetMegabytes(50)).targetIsReachable(duration: 100, audioBitrate: 128_000))
        #expect(ExportSettings().targetIsReachable(duration: 100, audioBitrate: 1_000_000_000))
        #expect(ExportSettings(videoSize: .targetMegabytes(.infinity)).targetIsReachable(duration: 10, audioBitrate: 0))
        #expect(ExportSettings(videoSize: .targetMegabytes(0)).targetIsReachable(duration: 10, audioBitrate: 0))
    }

    // MARK: Colour tags

    private func tags(primaries: CFString? = nil, transfer: CFString? = nil, matrix: CFString? = nil) -> VideoFilter.SourceColor {
        VideoFilter.SourceColor(facts: Facts(subType: kCMVideoCodecType_HEVC, primaries: primaries as String?,
                                             transfer: transfer as String?, matrix: matrix as String?))
    }

    @Test func hdrKeepsATaggedP3AndDefaultsToBT2020WhenUntagged() {
        let p3 = tags(primaries: kCMFormatDescriptionColorPrimaries_P3_D65, transfer: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG,
                      matrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        #expect(p3.primaries == AVVideoColorPrimaries_P3_D65 && p3.matrix == AVVideoYCbCrMatrix_ITU_R_709_2)
        let bare = tags(transfer: kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ)
        #expect(bare.primaries == AVVideoColorPrimaries_ITU_R_2020 && bare.matrix == AVVideoYCbCrMatrix_ITU_R_2020)
        #expect(bare.fileTags.primaries == nil && !bare.fileTags.isComplete)
    }

    @Test func standardDefinitionAndTransferTagsSurvive() {
        let sd = tags(primaries: kCMFormatDescriptionColorPrimaries_SMPTE_C, transfer: kCMFormatDescriptionTransferFunction_ITU_R_709_2,
                      matrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4)
        #expect(sd.primaries == AVVideoColorPrimaries_SMPTE_C && sd.matrix == AVVideoYCbCrMatrix_ITU_R_601_4 && sd.fileTags.isComplete)
        #expect(tags(transfer: kCMFormatDescriptionTransferFunction_sRGB).transfer == AVVideoTransferFunction_IEC_sRGB)
        #expect(tags(transfer: kCMFormatDescriptionTransferFunction_Linear).transfer == AVVideoTransferFunction_Linear)
        #expect(tags(transfer: kCMFormatDescriptionTransferFunction_UseGamma).transfer == AVVideoTransferFunction_IEC_sRGB)
        let plain = tags()
        #expect(plain.primaries == AVVideoColorPrimaries_ITU_R_709_2 && plain.transfer == AVVideoTransferFunction_ITU_R_709_2 && !plain.isHDR)
    }

    // MARK: Settings ladder

    private func spec(_ color: VideoFilter.SourceColor, retag: Bool) -> VideoFilter.EncodeSpec {
        VideoFilter.EncodeSpec(bitRate: 8_000_000, frameRate: 30, frameCount: 300, outputSize: CGSize(width: 1920, height: 1080),
                               color: color, retag: retag)
    }

    @Test func theLadderGetsPlainerAndKeepsTheBitRate() {
        let color = tags(primaries: kCMFormatDescriptionColorPrimaries_ITU_R_2020, transfer: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG,
                         matrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_2020)
        let ladder = VideoFilter.videoSettingsLadder(spec(color, retag: true))
        #expect(ladder.count == 4)
        for step in ladder {
            #expect(step[AVVideoWidthKey] as? Int == 1920 && step[AVVideoHeightKey] as? Int == 1080)
            #expect((step[AVVideoCompressionPropertiesKey] as? [String: Any])?[AVVideoAverageBitRateKey] as? Int == 8_000_000)
            #expect(step[AVVideoColorPropertiesKey] != nil)
        }
        let last = ladder[3][AVVideoCompressionPropertiesKey] as? [String: Any]
        #expect(last?[AVVideoProfileLevelKey] == nil)
        #expect((ladder[0][AVVideoCompressionPropertiesKey] as? [String: Any])?[AVVideoProfileLevelKey] != nil)
    }

    @Test func onlyAChosenSizeGetsACeilingAndTheStepsAfterItAreUnchanged() {
        let key = kVTCompressionPropertyKey_DataRateLimits as String
        func limits(_ step: [String: Any]) -> [NSNumber]? { (step[AVVideoCompressionPropertiesKey] as? [String: Any])?[key] as? [NSNumber] }
        var chosen = spec(tags(), retag: true)
        let plain = VideoFilter.videoSettingsLadder(chosen)
        #expect(plain.allSatisfy { limits($0) == nil })
        chosen.capsRate = true
        let capped = VideoFilter.videoSettingsLadder(chosen)
        #expect(capped.count == plain.count + 1)
        // 8 Mbit/s, one and a half times over, in bytes for one second.
        #expect(limits(capped[0]) == [1_500_000, 1])
        #expect(capped.dropFirst().allSatisfy { limits($0) == nil })
    }

    @Test func aPassthroughNeverRetagsWhatTheFileLeavesOut() {
        let untagged = tags()
        #expect(VideoFilter.videoSettingsLadder(spec(untagged, retag: false)).allSatisfy { $0[AVVideoColorPropertiesKey] == nil })
        #expect(VideoFilter.videoSettingsLadder(spec(untagged, retag: true)).allSatisfy { $0[AVVideoColorPropertiesKey] != nil })
        let hlgOnly = tags(transfer: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG)
        #expect(VideoFilter.videoSettingsLadder(spec(hlgOnly, retag: false)).allSatisfy { $0[AVVideoColorPropertiesKey] == nil })
        let full = tags(primaries: kCMFormatDescriptionColorPrimaries_P3_D65, transfer: kCMFormatDescriptionTransferFunction_ITU_R_709_2,
                        matrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        let colors = VideoFilter.videoSettingsLadder(spec(full, retag: false))[0][AVVideoColorPropertiesKey] as? [String: String]
        #expect(colors?[AVVideoColorPrimariesKey] == AVVideoColorPrimaries_P3_D65)
    }

    // MARK: Pipeline size

    @Test func framesInFlightShrinkWithThePicture() {
        #expect(VideoLimits.inFlight(pixels: 1920 * 1080) == 3)
        #expect(VideoLimits.inFlight(pixels: 3840 * 2160) == 3)
        #expect(VideoLimits.inFlight(pixels: 4000 * 3000) == 2)
        #expect(VideoLimits.inFlight(pixels: 5760 * 3240) == 1)
        #expect(VideoLimits.inFlight(pixels: 7680 * 4320) == 1)
        #expect(VideoLimits.inFlight(requested: 1, pixels: 100) == 1)
        #expect(VideoLimits.inFlight(requested: 0, pixels: 100) == 1)
    }

    // MARK: Grade failures

    @Test func gradeFailuresWarnOrFail() {
        #expect(VideoLimits.gradeVerdict(failed: 0, total: 1000) == .clean)
        #expect(VideoLimits.gradeVerdict(failed: 1, total: 1000) == .warn)
        #expect(VideoLimits.gradeVerdict(failed: 3, total: 10_000) == .warn)
        #expect(VideoLimits.gradeVerdict(failed: 4, total: 100_000) == .fail)
        #expect(VideoLimits.gradeVerdict(failed: 2, total: 100) == .fail)
        // A short clip is judged by the count alone: one lost frame of 30 is a warning, five are a failure.
        #expect(VideoLimits.gradeVerdict(failed: 1, total: 30) == .warn)
        #expect(VideoLimits.gradeVerdict(failed: 3, total: 30) == .warn)
        #expect(VideoLimits.gradeVerdict(failed: 5, total: 30) == .fail)
        #expect(VideoLimits.gradeVerdict(failed: 1, total: 300) == .warn)
        #expect(VideoLimits.gradeVerdict(failed: 2, total: 99) == .warn)
        let counter = GradeFailures()
        counter.record(); counter.record()
        #expect(counter.count == 2)
    }

    // MARK: Bars

    @Test func letterboxSizesAndOffsetsAreEven() {
        let fit = ExportSettings(scaleMode: .fit)
        let cases: [(CGSize, CGSize)] = [(CGSize(width: 1001, height: 563), CGSize(width: 1920, height: 1080)),
                                         (CGSize(width: 1437, height: 1001), CGSize(width: 854, height: 480)),
                                         (CGSize(width: 999, height: 2001), CGSize(width: 1920, height: 1080)),
                                         (CGSize(width: 4000, height: 3000), CGSize(width: 1280, height: 720))]
        for (source, output) in cases {
            let t = fit.scaleTransform(from: source, to: output)
            let box = CGRect(x: t.tx, y: t.ty, width: source.width * t.a, height: source.height * t.d)
            for value in [box.minX, box.minY, box.width, box.height] {
                #expect(value.truncatingRemainder(dividingBy: 2) == 0, "\(source) in \(output): \(box)")
            }
            #expect(CGRect(origin: .zero, size: output).contains(box))
        }
    }

    // MARK: Metadata

    @Test func creationDateIsAddedOnlyWhenMissing() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let added = VideoFilter.withCreationDate([], date: date)
        #expect(added.count == 1 && added[0].identifier == .quickTimeMetadataCreationDate)
        #expect((added[0].value as? String)?.hasPrefix("2023-11-1") == true)
        #expect(VideoFilter.withCreationDate(added, date: date).count == 1)
        #expect(VideoFilter.withCreationDate([], date: nil).isEmpty)
    }
}
