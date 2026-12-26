@preconcurrency import AVFoundation
import CameraLUTRender
import CoreMedia
import CoreImage
import VideoToolbox

/// Small movies written inside a test, so the export is tested on real files without any fixture.
enum TestClip {
    struct Spec {
        var width = 640
        var height = 360
        var seconds = 2.0
        var fps: Int32 = 30
        var ntsc = false
        var codec = AVVideoCodecType.h264
        var tenBit = false
        var bitRate = 2_000_000
        var audio = true
        var metadata = true
        /// A turn of the stored picture, as a phone writes a portrait movie.
        var transform = CGAffineTransform.identity
        /// HLG with the static HDR metadata an HDR10-style file carries.
        var hdr = false
        /// A second, unrelated video track.
        var secondVideo = false
        /// A real colour reference in the movie's metadata, in place of the placeholder item with the same identifier.
        var reference: CameraColorReference?
        /// Every frame one flat grey (this value, 0...255) and never changing: for tests that follow a picture's level.
        var flat: UInt8?
        var flashRange: Range<Int>?
        /// How much random grain each frame gets (0, 1, 3, 7 or 15 levels). The full 15 is far harder to compress than any camera.
        var noise: UInt8 = 15
        /// Frames carry the Apple Log tag on their pixel buffers, to see whether the file ends up declaring it.
        var appleLog = false
        /// BT.2020 colour with the plain BT.709 transfer and no HDR metadata: how a log camera tags its footage.
        var wideSDR = false
        var matrix601 = false
        /// The picture begins this many seconds after 0:00 (an empty edit before it), as some cameras and editors write it.
        var start = 0.0
        /// The first video track is marked as not enabled (with `secondVideo`, the second is then the picture).
        var firstVideoDisabled = false
        var captureJSON: String?
        var slateQR: String?
        var slateFrames: Int?
    }

    static let customItems: [(String, String)] = [
        ("mdta/com.bokki.colorreference", "reference-chart-v1"),
        ("mdta/com.taption.shotguide.capture", #"{"captureID":"capture-0042"}"#),
    ]

    static func make(_ spec: Spec = Spec()) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if spec.metadata {
            var items = customItems.map { identifier, value -> AVMetadataItem in
                let item = AVMutableMetadataItem()
                item.identifier = AVMetadataIdentifier(rawValue: identifier)
                item.dataType = kCMMetadataBaseDataType_UTF8 as String
                let capture = identifier == "mdta/com.taption.shotguide.capture" ? spec.captureJSON : nil
                item.value = (capture ?? value) as NSString
                return item
            }
            if let reference = spec.reference, let real = try? reference.quickTimeMetadataItem() {
                items = items.filter { $0.identifier != real.identifier } + [real]
            }
            writer.metadata = items
        }
        var compression: [String: Any] = [AVVideoAverageBitRateKey: spec.bitRate, AVVideoExpectedSourceFrameRateKey: spec.fps]
        if spec.tenBit { compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String }
        if spec.hdr {
            func be(_ values: [UInt32], bytes: [Int]) -> Data {
                var data = Data()
                for (value, count) in zip(values, bytes) { for shift in stride(from: (count - 1) * 8, through: 0, by: -8) { data.append(UInt8((value >> UInt32(shift)) & 0xFF)) } }
                return data
            }
            compression[kVTCompressionPropertyKey_MasteringDisplayColorVolume as String] =
                be([13250, 34500, 7500, 3000, 34000, 16000, 15635, 16450, 10_000_000, 1], bytes: [2, 2, 2, 2, 2, 2, 2, 2, 4, 4])
            compression[kVTCompressionPropertyKey_ContentLightLevelInfo as String] = be([1000, 400], bytes: [2, 2])
        }
        var settings: [String: Any] = [
            AVVideoCodecKey: spec.codec, AVVideoWidthKey: spec.width, AVVideoHeightKey: spec.height,
            AVVideoCompressionPropertiesKey: compression,
        ]
        if spec.hdr {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        if spec.matrix601 {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_601_4
            ]
        }
        if spec.wideSDR {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoIn.transform = spec.transform
        if spec.ntsc { videoIn.mediaTimeScale = spec.fps * 1000 }
        videoIn.expectsMediaDataInRealTime = false
        videoIn.marksOutputTrackAsEnabled = !spec.firstVideoDisabled
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            // A phone's encoder refuses 8-bit pictures for an HLG movie (-12902 on the iPhone 11 Pro), so HDR is fed 10-bit ones.
            kCVPixelBufferPixelFormatTypeKey as String: spec.hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: spec.width, kCVPixelBufferHeightKey as String: spec.height,
        ])
        writer.add(videoIn)
        var secondIn: AVAssetWriterInput?
        if spec.secondVideo {
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180,
            ])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            secondIn = input
        }
        let sampleRate = 44_100.0
        var audioIn: AVAssetWriterInput?
        if spec.audio {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            ])
            input.expectsMediaDataInRealTime = false
            input.languageCode = "eng"
            writer.add(input)
            audioIn = input
        }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let frames = Int(Double(spec.fps) * spec.seconds)
        let totalAudio = Int64(sampleRate * spec.seconds)
        let group = DispatchGroup()
        let failure = Failure()
        // Each input feeds itself when the writer has room, so none waits on another (the writer interleaves them).
        func feed(_ input: AVAssetWriterInput, label: String, next: @escaping () -> CMSampleBuffer?) {
            group.enter()
            let queue = DispatchQueue(label: "clip.\(label)")
            nonisolated(unsafe) var done = false
            input.requestMediaDataWhenReady(on: queue) {
                while !done, input.isReadyForMoreMediaData {
                    if let sample = next() {
                        if !input.append(sample) { failure.set(writer.error); done = true; input.markAsFinished(); group.leave() }
                    } else {
                        done = true
                        input.markAsFinished()
                        group.leave()
                    }
                }
            }
        }
        // Encode a real QR at integer scale with a white quiet zone, then run through the MOV encoder.
        let qr: CIImage? = spec.slateQR.flatMap { payload in
            guard let image = CIFilter(name: "CIQRCodeGenerator", parameters: [
                "inputMessage": Data(payload.utf8), "inputCorrectionLevel": "M"
            ])?.outputImage else { return nil }
            let scale = floor(CGFloat(min(spec.width, spec.height)) / (image.extent.width + 8))
            let scaled = image.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let x = floor((CGFloat(spec.width) - scaled.extent.width) / 2)
            let y = floor((CGFloat(spec.height) - scaled.extent.height) / 2)
            return scaled.transformed(by: CGAffineTransform(translationX: x, y: y))
                .composited(over: CIImage(color: .white))
                .cropped(to: CGRect(x: 0, y: 0, width: spec.width, height: spec.height))
        }
        let qrContext = qr.map { _ in CIContext(options: [.useSoftwareRenderer: true]) }
        nonisolated(unsafe) var index = 0
        feed(videoIn, label: "video") {
            guard index < frames, let pool = adaptor.pixelBufferPool else { return nil }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let buffer = made else { return nil }
            if let qr, let qrContext, index < (spec.slateFrames ?? frames) { qrContext.render(qr, to: buffer) }
            else if spec.hdr { paintTenBit(buffer, frame: index) }
            else { paint(buffer, frame: index, flat: spec.flashRange?.contains(index) == true ? 222 : spec.flat, noise: spec.noise) }
            if spec.appleLog {
                CVBufferSetAttachment(buffer, kCVImageBufferLogTransferFunctionKey, kCVImageBufferLogTransferFunction_AppleLog, .shouldPropagate)
            }
            let step: Int64 = spec.ntsc ? 1001 : 1
            let scale = spec.ntsc ? spec.fps * 1000 : spec.fps
            let time = CMTime(value: Int64(index) * step + Int64((spec.start * Double(scale)).rounded()), timescale: scale)
            index += 1
            return sampleBuffer(buffer, time: time, fps: scale, step: step)
        }
        if let secondIn {
            nonisolated(unsafe) var second = 0
            feed(secondIn, label: "second") {
                guard second < frames else { return nil }
                var plain: CVPixelBuffer?
                CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA,
                                    [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &plain)
                defer { second += 1 }
                return plain.flatMap { sampleBuffer($0, time: CMTime(value: Int64(second), timescale: spec.fps), fps: spec.fps) }
            }
        }
        if let audioIn {
            nonisolated(unsafe) var audioFrame: Int64 = 0
            feed(audioIn, label: "audio") {
                guard audioFrame < totalAudio else { return nil }
                let count = Int(min(1024, totalAudio - audioFrame))
                let start = audioFrame
                let tone = (0..<count).map { Int16(8000 * sin(Double(start + Int64($0)) * 0.05)) }
                audioFrame += Int64(count)
                return pcm(tone, start: start, rate: sampleRate)
            }
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in group.notify(queue: .global()) { done.resume() } }
        if let error = failure.error { throw error }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return url
    }

    private final class Failure: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Error?
        var error: Error? { lock.withLock { stored } }
        func set(_ error: Error?) { lock.withLock { stored = stored ?? error ?? CocoaError(.fileWriteUnknown) } }
    }

    /// A moving gradient with noise, so the encoder has something to spend its bit rate on.
    private static func paint(_ buffer: CVPixelBuffer, frame: Int, flat: UInt8? = nil, noise amount: UInt8 = 15) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let rawBase = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        if let flat {
            let packed = UInt32(flat) | (UInt32(flat) << 8) | (UInt32(flat) << 16) | (0xFF00_0000 as UInt32)
            for y in 0..<height {
                let px = (rawBase + y * stride).assumingMemoryBound(to: UInt32.self)
                for x in 0..<width { px[x] = packed }
            }
            return
        }
        // Pixel-identical to the naive per-pixel loop, without integer division or checked indexing inside the inner loop.
        let xR = [UInt8](unsafeUninitializedCapacity: width) { buffer, count in
            for x in 0..<width { buffer[x] = UInt8(truncatingIfNeeded: (x &* 255) / width &+ frame &* 4) }
            count = width
        }
        var seed = UInt32(truncatingIfNeeded: frame &* 2_654_435_761 &+ 12_345)
        xR.withUnsafeBufferPointer { xRP in
            for y in 0..<height {
                let gBase = UInt8(truncatingIfNeeded: (y &* 255) / height)
                let rowSum = y &+ frame &* 3
                var bQuot = UInt8(truncatingIfNeeded: rowSum / 3)
                var bRem = rowSum % 3
                let px = (rawBase + y * stride).assumingMemoryBound(to: UInt32.self)
                for x in 0..<width {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let noise = UInt8(truncatingIfNeeded: seed >> 28) & amount
                    let r = xRP[x] &+ noise
                    let g = gBase &+ noise
                    let b = bQuot &+ noise
                    px[x] = UInt32(r) | (UInt32(g) << 8) | (UInt32(b) << 16) | (0xFF00_0000 as UInt32)
                    bRem &+= 1
                    if bRem == 3 { bRem = 0; bQuot &+= 1 }
                }
            }
        }
    }

    /// A moving grey ramp in a 10-bit 4:2:0 buffer (video range, the ten bits at the top of each 16).
    private static func paintTenBit(_ buffer: CVPixelBuffer, frame: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        for plane in 0..<CVPixelBufferGetPlaneCount(buffer) {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { return }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let height = CVPixelBufferGetHeightOfPlane(buffer, plane)
            // The second plane holds a Cb and a Cr for each of its pixels.
            let samples = CVPixelBufferGetWidthOfPlane(buffer, plane) * (plane == 0 ? 1 : 2)
            for y in 0..<height {
                let row = (base + y * stride).assumingMemoryBound(to: UInt16.self)
                for x in 0..<samples { row[x] = UInt16(plane == 0 ? 64 + (x + frame * 4) % 877 : 512) << 6 }
            }
        }
    }

    private static func sampleBuffer(_ buffer: CVPixelBuffer, time: CMTime, fps: Int32, step: Int64 = 1) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: step, timescale: fps), presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &sample)
        return sample
    }

    private static func pcm(_ samples: [Int16], start: Int64, rate: Double) -> CMSampleBuffer? {
        var description = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                                      mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                                      mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                                                      mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        let bytes = samples.count * 2
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil,
                                           offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let format, let block else { return nil }
        _ = samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format,
                                                             sampleCount: samples.count,
                                                             presentationTimeStamp: CMTime(value: start, timescale: CMTimeScale(rate)),
                                                             packetDescriptions: nil, sampleBufferOut: &sample)
        return sample
    }
}

/// What a movie file says about itself, read back the way a player would.
struct ClipFacts {
    var size = CGSize.zero
    var transform = CGAffineTransform.identity
    var codec: FourCharCode = 0
    var bitDepth = 8
    var frames = 0
    var times: [CMTime] = []
    // AVAssetReader can also return zero-sample boundary buffers at the movie clock.
    var frameTimes: [CMTime] = []
    var dataRate = 0.0
    var audioBytes = Data()
    var audioTracks = 0
    var videoTracks = 0
    var metadataIdentifiers: [String] = []
    var metadataValues: [String: String] = [:]
    var language: String?
    var extensions: [String: Any] = [:]
    var timeScale: CMTimeScale = 0

    static func read(_ url: URL) async throws -> ClipFacts {
        var facts = ClipFacts()
        let asset = AVURLAsset(url: url)
        let videos = try await asset.loadTracks(withMediaType: .video)
        facts.videoTracks = videos.count
        guard let video = videos.first else { return facts }
        facts.size = try await video.load(.naturalSize)
        facts.transform = try await video.load(.preferredTransform)
        facts.dataRate = Double(try await video.load(.estimatedDataRate))
        facts.timeScale = try await video.load(.naturalTimeScale)
        if let format = try await video.load(.formatDescriptions).first {
            facts.codec = CMFormatDescriptionGetMediaSubType(format)
            facts.extensions = (CMFormatDescriptionGetExtensions(format) as? [String: Any]) ?? [:]
            let atoms = facts.extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String: Any]
            if let header = atoms?["hvcC"] as? Data, header.count > 17 { facts.bitDepth = Int(header[header.startIndex + 17] & 7) + 8 }
        }
        let reader = try AVAssetReader(asset: asset)
        let videoOut = AVAssetReaderTrackOutput(track: video, outputSettings: nil)
        reader.add(videoOut)
        var audioOut: AVAssetReaderTrackOutput?
        let audio = try await asset.loadTracks(withMediaType: .audio)
        facts.audioTracks = audio.count
        if let track = audio.first {
            audioOut = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(audioOut!)
            facts.language = try await track.load(.languageCode)
        }
        reader.startReading()
        while let sample = videoOut.copyNextSampleBuffer() {
            facts.frames += CMSampleBufferGetNumSamples(sample)
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            if time.isValid { facts.times.append(time) }
            if time.isValid && CMSampleBufferGetNumSamples(sample) > 0 { facts.frameTimes.append(time) }
        }
        facts.times.sort()
        while let sample = audioOut?.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            data.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!) }
            facts.audioBytes.append(data)
        }
        for item in try await asset.load(.metadata) {
            guard let id = item.identifier?.rawValue else { continue }
            facts.metadataIdentifiers.append(id)
            if let value = try await item.load(.stringValue) { facts.metadataValues[id] = value }
        }
        return facts
    }
}
