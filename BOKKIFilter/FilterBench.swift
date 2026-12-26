import CameraLUTRender
#if DEBUG
import AVFoundation
import ImageIO
import CoreImage
import UIKit
import VideoToolbox
import simd

/// Numbers and text gathered off the main actor, handed back once.
private struct BenchValues: @unchecked Sendable { var values: [String: Any] }

/// Debug builds measure themselves when launched with `-BokkiBench photo,parse,encoders,video,soak,verify,cancel`,
/// reading `bench-12mp.jpg`, `bench-4k.mov`, `bench-soak.mov` and `verify-*` in Documents and writing `bench-result.json`.
enum FilterBench {
    private static let lookID: String = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-BokkiBenchLook"), arguments.indices.contains(index + 1) else { return "shotguide-zurich_gold" }
        return arguments[index + 1]
    }()

    @MainActor
    static func runIfAsked(looks: [FilterLook], engine: FilterEngine) async {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-BokkiBench"), arguments.indices.contains(index + 1) else { return }
        let parts = arguments[index + 1].split(separator: ",").map(String.init)
        UIApplication.shared.isIdleTimerDisabled = true
        let log = Log()
        stallLog = log
        log.add("parts", arguments[index + 1])
        log.add("device", UIDevice.current.name + " " + UIDevice.current.systemVersion)
        let watcher = AppStateWatcher()
        if parts.contains("photo") { await photo(looks: looks, engine: engine, log: log) }
        if parts.contains("video") { await video(looks: looks, log: log, clip: "bench-4k.mov") }
        if parts.contains("frames") { await frames(looks: looks, log: log) }
        if parts.contains("soak") { await video(looks: looks, log: log, clip: "bench-soak.mov") }
        if parts.contains("parse") { parse(log: log) }
        if parts.contains("import") { await importSteps(looks: looks, engine: engine, log: log) }
        if parts.contains("encoders") { encoders(log: log) }
        if parts.contains("verify") { await verify(looks: looks, log: log) }
        if parts.contains("cancel") { await cancel(looks: looks, log: log) }
        if parts.contains("dlog") { await dlog(looks: looks, log: log) }
        if parts.contains("preview") { await previewMatch(looks: looks, log: log) }
        if parts.contains("batch") { await batch(looks: looks, engine: engine, log: log) }
        if parts.contains("sam") { await sam(engine: engine, log: log) }
        if parts.contains("raw") { await raw(engine: engine, log: log) }
        if parts.contains("brush") { await brush(engine: engine, log: log) }
        if parts.contains("memory") { await memory(looks: looks, engine: engine, log: log) }
        if parts.contains("order") { await order(looks: looks, engine: engine, log: log) }
        if parts.contains("poster") { await poster(looks: looks, engine: engine, log: log) }
        if parts.contains("chart34") { await chart34(engine: engine, log: log) }
        log.add("left_foreground", watcher.count)
        log.add("done", true)
    }

    // MARK: RAW develop

    /// `bench-raw.dng` in Documents developed by both engines at several boosts: time, memory, and the mean level and share of
    /// near-white pixels of the preview, against the picture the camera put inside the file (`raw_reference_*`).
    private static func raw(engine: FilterEngine, log: Log) async {
        // Every `bench-raw*.dng` in Documents, each logged under `raw<name>_…` (the plain bench-raw.dng under `raw_…`).
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: documents?.path ?? "")) ?? [])
            .filter { $0.hasPrefix("bench-raw") && $0.hasSuffix(".dng") }.sorted()
            .filter { name in
                // `-BokkiBenchRawOnly x3` runs only the files whose name holds that text.
                let arguments = ProcessInfo.processInfo.arguments
                guard let at = arguments.firstIndex(of: "-BokkiBenchRawOnly"), arguments.indices.contains(at + 1) else { return true }
                return name.contains(arguments[at + 1])
            }
        if names.isEmpty { log.add("raw_error", "no bench-raw*.dng") }
        for name in names {
            guard let documents, let data = try? Data(contentsOf: documents.appendingPathComponent(name)) else { continue }
            let key = "raw" + name.dropFirst("bench-raw".count).dropLast(".dng".count)
            await rawOne(data, key: String(key), engine: engine, log: log)
        }
    }

    private static func rawOne(_ data: Data, key: String, engine: FilterEngine, log: Log) async {
        let context = CIContext(options: [.cacheIntermediates: false])
        func stats(_ image: CIImage) -> (mean: Double, clipped: Double)? {
            let extent = image.extent.integral
            let k = min(1, 256 / max(extent.width, extent.height))
            let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
            let bounds = small.extent.integral
            let w = Int(bounds.width), h = Int(bounds.height)
            guard w > 0, h > 0 else { return nil }
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            context.render(small, toBitmap: &bytes, rowBytes: w * 4, bounds: bounds, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            var sum = 0.0, clipped = 0.0
            for i in stride(from: 0, to: bytes.count, by: 4) {
                let y = 0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])
                sum += y
                if y >= 250 { clipped += 1 }
            }
            return (sum / Double(w * h), clipped / Double(w * h))
        }
        if let reference = CIRAWFilter(imageData: data, identifierHint: nil)?.previewImage, let r = stats(reference) {
            log.add("\(key)_reference_mean", r.mean)
            log.add("\(key)_reference_clipped", r.clipped)
        } else {
            log.add("\(key)_reference_mean", "none")
        }
        // What the system's own rendering of the file looks like (the picture Photos shows): the target for brightness and highlights.
        if let legacy = CIImage(data: data, options: [.applyOrientationProperty: true]), let r = stats(legacy) {
            log.add("\(key)_system_mean", r.mean)
            log.add("\(key)_system_clipped", r.clipped)
        }
        if let thumb = CGImageSourceCreateWithData(data as CFData, nil).flatMap({ CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageIfAbsent: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary) }),
           let r = stats(CIImage(cgImage: thumb)) {
            log.add("\(key)_thumbnail_mean", r.mean)
            log.add("\(key)_thumbnail_clipped", r.clipped)
        }
        log.add("\(key)_bayer_available", BayerRawImage(dngData: data) != nil)
        for (name, kind) in [("apple", RawDevelopEngine.appleCIRAW), ("own", RawDevelopEngine.bokkiMetalZero)] {
            for boost in [Float(0), 0.1, 0.2, 0.35] {
                var params = RawDevelopParams.standard
                params.engine = kind
                params.boostAmount = boost
                var loaded: FilterEngine.Photo?
                let ms = await timedAsync { loaded = await engine.load(data, rawDevelop: params) }
                guard let photo = loaded else { log.add("\(key)_\(name)_\(boost)_error", "load failed"); continue }
                let tag = "\(key)_\(name)_b\(Int(boost * 100))"
                log.add(tag + "_engine", photo.rawEngine?.rawValue ?? "none")
                log.add(tag + "_load_ms", ms)
                log.add(tag + "_footprint_mb", footprintMB())
                if let s = stats(photo.preview) {
                    log.add(tag + "_mean", s.mean)
                    log.add(tag + "_clipped", s.clipped)
                }
            }
        }
        let look = FilterEngine.loadLooks().dropFirst().first
        if let look {
            var photo: FilterEngine.Photo?
            photo = await engine.load(data)
            if let photo {
                var url: URL?
                let ms = await timedAsync { url = try? await engine.export(photo, look: look) }
                log.add("\(key)_export_ms", ms)
                log.add("\(key)_export_footprint_mb", footprintMB())
                if let url { log.add("\(key)_export_bytes", (try? Data(contentsOf: url).count) ?? 0); ExportFiles.discard(url) }
            }
        }
    }

    // MARK: Cut-out Pick

    /// The cut-out's Pick on the bundled sample: the model, the picture's embedding and one tap, each timed, with the error if one
    /// throws (`sam_*_error`). A step that never logs its time is where the app was stopped.
    private static func sam(engine: FilterEngine, log: Log) async {
        log.add("sam_available", MobileSAM.isAvailable)
        log.add("sam_units", MobileSAM.computeUnits.rawValue)
        guard let url = EditorModel.sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }),
              let data = try? Data(contentsOf: url), let photo = await engine.load(data) else {
            log.add("sam_error", "no sample photo")
            return
        }
        let image = photo.preview
        log.add("sam_started", true)
        log.add("sam_footprint_before_mb", footprintMB())
        let result = await Task.detached(priority: .userInitiated) {
            var out: [String: Any] = [:]
            let started = Date()
            do {
                try MobileSAM.shared.prepare()
                out["sam_load_ms"] = Date().timeIntervalSince(started) * 1000
                let embedStart = Date()
                let embedding = try MobileSAM.shared.embed(image)
                out["sam_embed_ms"] = Date().timeIntervalSince(embedStart) * 1000
                let again = Date()
                _ = try MobileSAM.shared.embed(image)
                out["sam_embed_again_ms"] = Date().timeIntervalSince(again) * 1000
                let tapped = Date()
                let mask = try MobileSAM.shared.mask(at: CGPoint(x: 0.5, y: 0.55), in: embedding, sensitivity: 1)
                out["sam_mask_ms"] = Date().timeIntervalSince(tapped) * 1000
                out["sam_mask_size"] = "\(mask.width)x\(mask.height)"
                if let grey = MaskCanvas(shape: CGSize(width: mask.width, height: mask.height), side: max(mask.width, mask.height)) {
                    grey.set(from: mask)
                    out["sam_mask_coverage"] = grey.coverage
                }
            } catch {
                out["sam_error"] = String(describing: error)
                out["sam_failed_after_ms"] = Date().timeIntervalSince(started) * 1000
            }
            return BenchValues(values: out)
        }.value.values
        for (key, value) in result { log.add(key, value) }
        log.add("sam_footprint_after_mb", footprintMB())
    }

    // MARK: Cut-out brush

    /// What one move of the cut-out brush costs on the main actor: the stroke, the mask read back, the red overlay, and the
    /// blurred wash and join band that Blend width shows (`EditorModel.blendOverlay`/`blendBand`).
    @MainActor
    private static func brush(engine: FilterEngine, log: Log) async {
        guard let url = EditorModel.sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }),
              let data = try? Data(contentsOf: url), let photo = await engine.load(data),
              let canvas = MaskCanvas(shape: photo.preview.extent.size) else { log.add("brush_error", "no sample photo"); return }
        log.add("brush_canvas", "\(canvas.width)x\(canvas.height)")
        let moves = 60
        var stroke = 0.0, read = 0.0, overlay = 0.0, wash = 0.0, band = 0.0
        for move in 0..<moves {
            let a = CGPoint(x: 0.2 + 0.6 * Double(move) / Double(moves), y: 0.5)
            let b = CGPoint(x: 0.2 + 0.6 * Double(move + 1) / Double(moves), y: 0.52)
            stroke += timed { canvas.stroke(from: a, to: b, radius: 0.05, erase: false) }
            var mask: CGImage?
            read += timed { mask = canvas.image }
            guard let mask else { continue }
            overlay += timed { _ = EditorModel.overlay(of: mask) }
            wash += timed { _ = EditorModel.overlay(of: mask, feather: 0.02) }
            band += timed { _ = EditorModel.band(of: mask, feather: 0.02) }
        }
        let n = Double(moves)
        log.add("brush_stroke_ms", stroke / n)
        log.add("brush_mask_read_ms", read / n)
        log.add("brush_overlay_ms", overlay / n)
        log.add("brush_blend_wash_ms", wash / n)
        log.add("brush_blend_band_ms", band / n)
        log.add("brush_per_move_before_ms", (stroke + read + overlay + wash + band) / n)
        log.add("brush_per_move_after_ms", (stroke + read + overlay) / n)
    }

    // MARK: Memory

    /// The largest `bench-raw*.dng` in Documents, developed, cut out (a disc in the middle with a second look outside),
    /// exported once, then as a batch of 50 with its own layers: the most memory the app took at each step.
    private static func memory(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        let manager = FileManager.default
        guard let documents,
              let name = ((try? manager.contentsOfDirectory(atPath: documents.path)) ?? [])
                .filter({ $0.hasPrefix("bench-raw") && $0.hasSuffix(".dng") })
                .max(by: { (try? manager.attributesOfItem(atPath: documents.appendingPathComponent($0).path)[.size] as? Int) ?? 0
                          < (try? manager.attributesOfItem(atPath: documents.appendingPathComponent($1).path)[.size] as? Int) ?? 0 }),
              let look = looks.first(where: { $0.id == lookID }), let other = looks.last(where: { $0.id != lookID && $0.cube != nil })
        else { log.add("memory_error", "no bench-raw*.dng or looks"); return }
        let file = documents.appendingPathComponent(name)
        let watch = PeakWatch()
        log.add("memory_file", name)
        log.add("memory_start_mb", footprintMB())
        guard let data = try? Data(contentsOf: file), let photo = await engine.load(data) else { log.add("memory_error", "not developed"); return }
        log.add("memory_source", "\(Int(photo.source.extent.width))x\(Int(photo.source.extent.height))")
        log.add("memory_developed_mb", footprintMB())
        log.add("memory_developed_peak_mb", watch.takePeak())
        guard let canvas = MaskCanvas(shape: photo.preview.extent.size) else { return }
        canvas.dab(at: CGPoint(x: 0.5, y: 0.5), radius: 0.3, erase: false)
        guard let mask = canvas.image else { return }
        var cutout = Cutout(mask: mask)
        cutout.outsideLook = other
        let single = Date()
        do {
            let url = try await engine.export(photo, look: look, cutout: cutout)
            log.add("memory_single_bytes", (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            ExportFiles.discard(url)
        } catch { log.add("memory_single_error", String(describing: error)) }
        log.add("memory_single_seconds", Date().timeIntervalSince(single))
        log.add("memory_single_peak_mb", watch.takePeak())
        let own = BatchOwn(look: look, intensity: 1, usesFaces: true, light: .off, cutout: cutout)
        let items = (0..<50).map { index in
            BatchItem(name: "item-\(index).dng", weight: 1, isMovie: false, fetch: { _ in file }, discardSourceAfter: false, own: own)
        }
        let batchStart = Date()
        var after: [String: Any] = [:]
        do {
            let result = try await BatchExport.run(items: items, look: look, intensity: 1, usesFaces: true, engine: engine,
                                                   sink: { url, _ in try? FileManager.default.removeItem(at: url) }) { _ in }
            after["made"] = 50 - result.failed
            after["failed"] = result.failed
            after["failures"] = result.failures.prefix(3).map { "\($0.name): \($0.reason)" }
        } catch { after["error"] = String(describing: error) }
        after["seconds"] = Date().timeIntervalSince(batchStart)
        after["peak_mb"] = watch.takePeak()
        after["end_mb"] = footprintMB()
        after["thermal"] = ProcessInfo.processInfo.thermalState.rawValue
        log.add("memory_batch50", after)
        watch.stop()
    }

    // MARK: Frosted poster (todo §2.1)

    /// Measures Frosted Poster on real hardware: Vision subject mask coverage + blue/glass separation on `sample-photo`,
    /// 1800px preview added latency (target <= +40ms), and 12MP (`bench-12mp.jpg`) save time/memory delta & saved file validity.
    private static func poster(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        let look = looks.first(where: { $0.id == "shotguide-summer_platform" }) ?? looks.first(where: { $0.id == lookID }) ?? plainLook
        let spec = FrostedPoster(word: "BLOOM")
        var out: [String: Any] = ["look": look.id]

        if let sampleURL = EditorModel.sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }),
           let sampleData = try? Data(contentsOf: sampleURL),
           let samplePhoto = await engine.load(sampleData) {
            // Warm up once so Core Image pipeline compilation does not skew steady-state preview timing.
            _ = await engine.preview(samplePhoto, look: look, intensity: 1, usesFaces: true, poster: nil)
            _ = await engine.preview(samplePhoto, look: look, intensity: 1, usesFaces: true, poster: spec)

            let ciContext = CIContext(options: [.cacheIntermediates: false])
            do {
                let direct = try VisionCutout.subject(in: samplePhoto.preview)
                out["vision_subject_size"] = "\(direct.width)x\(direct.height)"
                if let bytes = SplitLook.grey(direct) {
                    out["vision_subject_coverage"] = SplitLook.coverage(bytes)
                }
            } catch {
                out["vision_subject_error"] = String(describing: error)
            }
            let mask = SplitLook.mask(for: samplePhoto.preview, context: ciContext)
            if let mask {
                out["sample_mask_size"] = "\(mask.width)x\(mask.height)"
                if let grey = MaskCanvas(shape: CGSize(width: mask.width, height: mask.height), side: max(mask.width, mask.height)) {
                    grey.set(from: mask)
                    out["sample_mask_coverage"] = grey.coverage
                }
            } else {
                out["sample_mask_size"] = "nil"
            }

            let runs = 5
            var plainSum = 0.0, posterSum = 0.0
            var lastRendered: UIImage?
            for _ in 0..<runs {
                plainSum += await timedAsync { _ = await engine.preview(samplePhoto, look: look, intensity: 1, usesFaces: true, poster: nil) }
                posterSum += await timedAsync { lastRendered = await engine.preview(samplePhoto, look: look, intensity: 1, usesFaces: true, poster: spec) }
            }
            let plainMs = plainSum / Double(runs)
            let posterMs = posterSum / Double(runs)
            out["preview_1800_plain_ms"] = plainMs
            out["preview_1800_poster_ms"] = posterMs
            out["preview_1800_added_ms"] = posterMs - plainMs

            // Inspect lower poster half for distinct blue background pixels vs frosted subject pixels.
            if let cg = lastRendered?.cgImage,
               let p = LookScopes.pixels(CIImage(cgImage: cg), context: ciContext) {
                let startRow = Int(Double(p.height) * 0.56)
                var blueDominant = 0, neutralOrWarm = 0, total = 0
                for y in stride(from: startRow, to: p.height, by: 2) {
                    for x in stride(from: 0, to: p.width, by: 2) {
                        let i = (y * p.width + x) * 4
                        let r = Int(p.bytes[i]), g = Int(p.bytes[i + 1]), b = Int(p.bytes[i + 2])
                        total += 1
                        if b - r >= 25 && b >= g { blueDominant += 1 } else { neutralOrWarm += 1 }
                    }
                }
                out["lower_half_blue_share"] = total > 0 ? Double(blueDominant) / Double(total) : 0
                out["lower_half_subject_or_text_share"] = total > 0 ? Double(neutralOrWarm) / Double(total) : 0
            }
        }

        if let documents,
           let data12 = try? Data(contentsOf: documents.appendingPathComponent("bench-12mp.jpg")),
           let photo12 = await engine.load(data12) {
            out["save_12mp_size"] = "\(Int(photo12.source.extent.width))x\(Int(photo12.source.extent.height))"
            let watch = PeakWatch()
            defer { watch.stop() }
            let baseMB = footprintMB()
            _ = watch.takePeak()
            var plainSec = 0.0
            if let plainOut = try? await {
                let t = Date()
                let res = try await engine.exportWithFacts(photo12, look: look, intensity: 1, usesFaces: true, decor: nil)
                plainSec = Date().timeIntervalSince(t)
                return res
            }() {
                ExportFiles.discard(plainOut.url)
            }
            let plainPeak = max(0, watch.takePeak() - baseMB)

            var decor = Decoration()
            decor.poster = spec
            let baseMB2 = footprintMB()
            _ = watch.takePeak()
            let t2 = Date()
            do {
                let posterOut = try await engine.exportWithFacts(photo12, look: look, intensity: 1, usesFaces: true, decor: decor)
                let posterSec = Date().timeIntervalSince(t2)
                let posterPeak = max(0, watch.takePeak() - baseMB2)
                let fileBytes = (try? posterOut.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                var savedSize = "unreadable"
                if let src = CGImageSourceCreateWithURL(posterOut.url as CFURL, nil),
                   let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                   let w = props[kCGImagePropertyPixelWidth] as? Int,
                   let h = props[kCGImagePropertyPixelHeight] as? Int {
                    savedSize = "\(w)x\(h)"
                }
                ExportFiles.discard(posterOut.url)
                out["save_12mp_plain_s"] = plainSec
                out["save_12mp_poster_s"] = posterSec
                out["save_12mp_increase_pct"] = plainSec > 0 ? ((posterSec - plainSec) / plainSec) * 100 : 0
                out["save_12mp_plain_peak_delta_mb"] = plainPeak
                out["save_12mp_poster_peak_delta_mb"] = posterPeak
                out["save_12mp_extra_peak_mb"] = posterPeak - plainPeak
                out["save_12mp_saved_bytes"] = fileBytes
                out["save_12mp_saved_dimensions"] = savedSize
            } catch {
                out["save_12mp_error"] = String(describing: error)
            }
        }
        log.add("poster", out)
    }

    // MARK: Chart 34 real .cube verification

    /// Verifies real Chart 34 33^3 sRGB `.cube` files (`bench-chart34-phone.cube`, `bench-chart34-pad.cube` in Documents)
    /// inside an isolated `UserLooks` sandbox (never touching user's real `Yours`), testing restart reload, photo save,
    /// SDR movie export (timing + audio), and HLG 10-bit HDR color-tag preservation on real hardware.
    private static func chart34(engine: FilterEngine, log: Log) async {
        guard let documents else { return }
        let phoneCube = documents.appendingPathComponent("bench-chart34-phone.cube")
        let padCube = documents.appendingPathComponent("bench-chart34-pad.cube")
        guard FileManager.default.fileExists(atPath: phoneCube.path),
              FileManager.default.fileExists(atPath: padCube.path) else {
            log.add("chart34_error", "missing bench-chart34-*.cube in Documents")
            return
        }

        let sandboxDir = FileManager.default.temporaryDirectory.appendingPathComponent("chart34-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "bokki.bench.chart34.\(UUID().uuidString)"
        guard let sandboxDefaults = UserDefaults(suiteName: suiteName) else { return }
        try? FileManager.default.createDirectory(at: sandboxDir, withIntermediateDirectories: true)
        let savedDir = UserLooks.baseDirectory
        let savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = sandboxDir
        UserLooks.defaults = sandboxDefaults
        defer {
            UserLooks.baseDirectory = savedDir
            UserLooks.defaults = savedDefaults
            sandboxDefaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: sandboxDir)
        }

        var out: [String: Any] = [:]
        do {
            let t0 = Date()
            let importedPhone = try UserLooks.importCube(from: phoneCube)
            let importMs = Date().timeIntervalSince(t0) * 1000
            let importedPad = try UserLooks.importCube(from: padCube)
            let reloaded = UserLooks.loadImported()
            out["import_phone_ms"] = importMs
            out["imported_count"] = reloaded.count
            out["distinct_ids"] = importedPhone.id != importedPad.id
            out["titles"] = reloaded.map(\.name)
            out["cube_dimension"] = importedPhone.cube?.descriptor.size ?? 0

            // Photo strength 0 vs strength 10 + HEIC save
            if let sampleURL = EditorModel.sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }),
               let sampleData = try? Data(contentsOf: sampleURL),
               let photo = await engine.load(sampleData),
               let p0 = await engine.preview(photo, look: importedPhone, intensity: 0, usesFaces: false)?.cgImage,
               let p10 = await engine.preview(photo, look: importedPhone, intensity: 1, usesFaces: false)?.cgImage {
                out["photo_s0_vs_s10"] = difference(p0, p10)
                let saved = try await engine.export(photo, look: importedPhone, intensity: 1, usesFaces: false)
                out["photo_saved_bytes"] = (try? saved.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                ExportFiles.discard(saved)
            }

            // SDR movie export (sample-video.mp4): verify graded difference, duration, and audio track preservation
            if let movieURL = Bundle.main.url(forResource: "sample-video", withExtension: "mp4") {
                let sdrOut = try await VideoFilter.export(movieURL, look: importedPhone, intensity: 1, usesFaces: false) { _ in }
                let srcAsset = AVURLAsset(url: movieURL)
                let outAsset = AVURLAsset(url: sdrOut.url)
                let srcDur = (try? await srcAsset.load(.duration).seconds) ?? 0
                let outDur = (try? await outAsset.load(.duration).seconds) ?? 0
                let outAudio = (try? await outAsset.loadTracks(withMediaType: .audio).count) ?? 0
                out["sdr_video_duration_in"] = srcDur
                out["sdr_video_duration_out"] = outDur
                out["sdr_video_duration_diff_s"] = abs(srcDur - outDur)
                out["sdr_video_audio_tracks"] = outAudio
                ExportFiles.discard(sdrOut.url)
            }

            // HLG 10-bit HDR video export (`verify-hlg10.mov` in Documents): verify transfer function & 10-bit preservation
            let hlgIn = documents.appendingPathComponent("verify-hlg10.mov")
            if FileManager.default.fileExists(atPath: hlgIn.path) {
                let hlgOut = try await VideoFilter.export(hlgIn, look: importedPhone, intensity: 1, usesFaces: false) { _ in }
                let outTrack = try? await AVURLAsset(url: hlgOut.url).loadTracks(withMediaType: .video).first
                let desc = (try? await outTrack?.load(.formatDescriptions))?.first
                let exts = (desc.flatMap { CMFormatDescriptionGetExtensions($0) as? [String: Any] }) ?? [:]
                out["hlg10_out_hdr"] = hlgOut.facts.isHDR
                out["hlg10_out_bit_depth"] = hlgOut.facts.bitDepth
                out["hlg10_out_size"] = "\(Int(hlgOut.facts.size.width))x\(Int(hlgOut.facts.size.height))"
                out["hlg10_transfer"] = (exts[kCMFormatDescriptionExtension_TransferFunction as String] as? String) ?? "none"
                out["hlg10_primaries"] = (exts[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String) ?? "none"
                ExportFiles.discard(hlgOut.url)
            }
        } catch {
            out["error"] = String(describing: error)
        }
        log.add("chart34", out)
    }

    // MARK: Look, then smaller (todo §2)

    /// The largest `bench-raw*.dng`, saved at each smaller size both ways: look first then smaller (today) and smaller first
    /// then the look. Time and peak memory of each, and how far apart the two pictures are (8-bit sRGB: largest and mean
    /// channel difference, mean and largest CIE76 ΔE, share of pixels over ΔE 2).
    private static func order(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        let manager = FileManager.default
        guard let documents,
              let name = ((try? manager.contentsOfDirectory(atPath: documents.path)) ?? [])
                .filter({ $0.hasPrefix("bench-raw") && $0.hasSuffix(".dng") })
                .max(by: { (try? manager.attributesOfItem(atPath: documents.appendingPathComponent($0).path)[.size] as? Int) ?? 0
                          < (try? manager.attributesOfItem(atPath: documents.appendingPathComponent($1).path)[.size] as? Int) ?? 0 }),
              let look = looks.first(where: { $0.id == lookID }),
              let data = try? Data(contentsOf: documents.appendingPathComponent(name)), let photo = await engine.load(data)
        else { log.add("order_error", "no bench-raw*.dng or look"); return }
        log.add("order_file", name)
        log.add("order_look", look.id)
        log.add("order_source", "\(Int(photo.source.extent.width))x\(Int(photo.source.extent.height))")
        let watch = PeakWatch()
        defer { watch.stop() }
        for edge in [4096, 2048, 1080] {
            var entry: [String: Any] = [:]
            _ = watch.takePeak()
            let base = footprintMB()
            var start = Date()
            let lookFirst = try? await engine.benchOrderRender(photo, look: look, maxLongEdge: edge, downscaleFirst: false)
            entry["look_first_ms"] = Date().timeIntervalSince(start) * 1000
            entry["look_first_peak_mb"] = watch.takePeak() - base
            start = Date()
            let smallFirst = try? await engine.benchOrderRender(photo, look: look, maxLongEdge: edge, downscaleFirst: true)
            entry["small_first_ms"] = Date().timeIntervalSince(start) * 1000
            entry["small_first_peak_mb"] = watch.takePeak() - base
            if let lookFirst, let smallFirst { entry.merge(difference(lookFirst, smallFirst)) { a, _ in a } } else { entry["error"] = "not drawn" }
            log.add("order_\(edge)", entry)
        }
    }

    /// How far apart two pictures of the same size are.
    private static func difference(_ a: CGImage, _ b: CGImage) -> [String: Any] {
        guard a.width == b.width, a.height == b.height else { return ["error": "sizes \(a.width)x\(a.height) / \(b.width)x\(b.height)"] }
        func bytes(_ image: CGImage) -> [UInt8] {
            var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
            out.withUnsafeMutableBytes { raw in
                let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                        bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return out
        }
        func lab(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> SIMD3<Double> {
            func linear(_ v: UInt8) -> Double { let c = Double(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let (lr, lg, lb) = (linear(r), linear(g), linear(b))
            let x = (0.4124 * lr + 0.3576 * lg + 0.1805 * lb) / 0.95047
            let y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
            let z = (0.0193 * lr + 0.1192 * lg + 0.9505 * lb) / 1.08883
            func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16 / 116 }
            return SIMD3(116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
        }
        let pa = bytes(a), pb = bytes(b)
        var maxChannel = 0, sumChannel = 0.0, sumE = 0.0, maxE = 0.0, over2 = 0
        let pixels = a.width * a.height
        for i in 0..<pixels {
            let o = i * 4
            for c in 0..<3 {
                let d = abs(Int(pa[o + c]) - Int(pb[o + c]))
                maxChannel = max(maxChannel, d)
                sumChannel += Double(d)
            }
            let e = simd_length(lab(pa[o], pa[o + 1], pa[o + 2]) - lab(pb[o], pb[o + 1], pb[o + 2]))
            sumE += e
            maxE = max(maxE, e)
            if e > 2 { over2 += 1 }
        }
        return ["size": "\(a.width)x\(a.height)", "max_channel_diff": maxChannel, "mean_channel_diff": sumChannel / Double(pixels * 3),
                "mean_dE": sumE / Double(pixels), "max_dE": maxE, "share_over_dE2": Double(over2) / Double(pixels)]
    }

    /// The most memory seen, sampled every 50 ms on its own thread.
    private final class PeakWatch: @unchecked Sendable {
        private let lock = NSLock()
        private var highest = 0.0
        private var running = true

        init() {
            Thread.detachNewThread { [self] in
                while lock.withLock({ running }) {
                    let now = FilterBench.footprintMB()
                    lock.withLock { highest = max(highest, now) }
                    Thread.sleep(forTimeInterval: 0.05)
                }
            }
        }

        /// The peak since the last call; the next one starts from now.
        func takePeak() -> Double {
            lock.withLock { defer { highest = 0 }; return max(highest, FilterBench.footprintMB()) }
        }

        func stop() { lock.withLock { running = false } }
    }

    // MARK: Photo

    private static func photo(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        log.add("parse_looks_ms", timed { _ = FilterEngine.loadLooks() })
        log.add("warm_up_ms", await timedAsync { await engine.warmUp() })
        guard let documents = documents,
              let data = try? Data(contentsOf: documents.appendingPathComponent("bench-12mp.jpg")) else {
            log.add("photo_error", "no bench-12mp.jpg")
            return
        }
        var loaded: FilterEngine.Photo?
        log.add("open_photo_ms", await timedAsync { loaded = await engine.load(data) })
        guard let photo = loaded, let plain = looks.first else { return }
        log.add("preview_original_ms", await timedAsync { _ = await engine.preview(photo, look: plain) })
        let sample = Array(looks.dropFirst().prefix(6))
        var first: [Double] = [], again: [Double] = []
        for look in sample { first.append(await timedAsync { await rendered(engine, photo, look) }) }
        for look in sample { again.append(await timedAsync { await rendered(engine, photo, look) }) }
        log.add("preview_first_ms", first)
        log.add("preview_again_ms", again)
        log.add("thumbnails_all_ms", await timedAsync {
            for look in looks { _ = await engine.thumbnail(photo, look: look)?.cgImage?.dataProvider?.data }
        })
        log.add("thumbnail_count", looks.count)
        if let look = looks.first(where: { $0.id == lookID }) {
            log.add("export_heic_ms", await timedAsync { _ = try? await engine.export(photo, look: look) })
        }
        log.add("photo_footprint_mb", footprintMB())
    }

    /// Reads the pixels too, in case the image would otherwise render only when first drawn.
    private static func rendered(_ engine: FilterEngine, _ photo: FilterEngine.Photo, _ look: FilterLook) async {
        _ = await engine.preview(photo, look: look)?.cgImage?.dataProvider?.data
    }

    // MARK: Frame time

    /// One 4K frame through each style to a pixel buffer, with no decoder or encoder around it.
    private static func frames(looks: [FilterLook], log: Log) async {
        guard let documents else { return }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: documents.appendingPathComponent("bench-4k.mov")))
        guard let cg = try? await generator.image(at: CMTime(seconds: 3, preferredTimescale: 600)).image else {
            log.add("frames_error", "no frame")
            return
        }
        let frame = CIImage(cgImage: cg)
        let renderer = CameraLUTRenderer()
        let context = CIContext(options: [.cacheIntermediates: false])
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(frame.extent.width), Int(frame.extent.height), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &buffer)
        guard let buffer else { return }
        let ids = ["zurich_gold", "brussels_comic", "rio_animation", "florence_sketch", "mumbai_watercolor", "mexico_city_oil",
                   "montreal_game", "porto_film", "manila_digicam", "cape_town_steps", "new_york_pop", "miami_neon", "las_vegas_flip"]
        let asked = ProcessInfo.processInfo.arguments.firstIndex(of: "-BokkiBenchFrames").map { ProcessInfo.processInfo.arguments[$0 + 1].split(separator: ",").map(String.init) }
        for id in asked ?? ids {
            guard let cube = looks.first(where: { $0.id == "shotguide-" + id })?.cube else { continue }
            var times = [Double]()
            for index in 0..<14 {
                guard let image = try? renderer.filteredImage(frame, lut: cube, intensity: 1, canvas: frame.extent) else { continue }
                let start = Date()
                _ = try? context.startTask(toRender: image, to: CIRenderDestination(pixelBuffer: buffer)).waitUntilCompleted()
                if index >= 2 { times.append(Date().timeIntervalSince(start) * 1000) }
            }
            times.sort()
            log.add("frame_\(id)", ["p50_ms": times[times.count / 2], "max_ms": times.last ?? 0, "thermal": ProcessInfo.processInfo.thermalState.rawValue])
            try? await Task.sleep(for: .seconds(3))
        }
    }

    // MARK: Video

    /// Frames the preview composition has produced, to read its speed while playing.
    nonisolated(unsafe) private static var previewFrames = 0
    static func countPreviewFrame() { previewFrames += 1 }

    /// Reads the live preview's speed from `-BokkiDemoVideo`, after the player has settled.
    static func notePreviewSpeed(seconds: Double) async {
        try? await Task.sleep(for: .seconds(3))
        let before = previewFrames
        try? await Task.sleep(for: .seconds(seconds))
        let fps = Double(previewFrames - before) / seconds
        guard let documents else { return }
        let text = "{\"preview_fps\": \(fps), \"footprint_mb\": \(footprintMB()), \"thermal\": \(ProcessInfo.processInfo.thermalState.rawValue)}"
        try? text.write(to: documents.appendingPathComponent("preview-result.json"), atomically: true, encoding: .utf8)
    }

    private static func video(looks: [FilterLook], log: Log, clip: String) async {
        guard let documents = documents,
              FileManager.default.fileExists(atPath: documents.appendingPathComponent(clip).path),
              let look = looks.first(where: { $0.id == lookID }) else {
            log.add("video_error", "no \(clip) or look")
            return
        }
        let source = documents.appendingPathComponent(clip)
        // There and back, so warming up late in the run counts against every setting alike.
        let flights = ProcessInfo.processInfo.arguments.contains("-BokkiBenchLook") ? [3, 3] : [1, 2, 3, 4, 4, 3, 2, 1]
        let runs: [(String, FilterLook?, Int)] = clip == "bench-4k.mov"
            ? [("no_lut", nil, 1)] + flights.enumerated().map { ("lut_\($1)_\($0 < 4 ? "a" : "b")", look, $1) }
            : [("soak_lut_\(VideoFilter.framesInFlight)", look, VideoFilter.framesInFlight)]
        for (name, look, inFlight) in runs {
            var entry = await measure(source, look: look, inFlight: inFlight)
            if let output = entry.removeValue(forKey: "output") as? URL { ExportFiles.discard(output) }
            log.add(name, entry)
            try? await Task.sleep(for: .seconds(15))
        }
    }

    nonisolated(unsafe) private static var stallLog: Log?

    /// Where an export is, so a stalled run says what it was waiting for.
    nonisolated(unsafe) static var exportStage = ""
    nonisolated(unsafe) static var audioSamples = 0

    private static func measure(_ source: URL, look: FilterLook?, intensity: Double = 1, inFlight: Int = VideoFilter.framesInFlight) async -> [String: Any] {
        var entry: [String: Any] = ["thermal_start": ProcessInfo.processInfo.thermalState.rawValue]
        let trace = Trace()
        let device = deviceCPU(), own = ownCPUSeconds()
        let watch = Task.detached {
            var last = "", same = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                let now = "\(exportStage), audio \(audioSamples)"
                same = now == last ? same + 1 : 0
                last = now
                if same == 6 { stallLog?.add("stall_\(source.lastPathComponent)", ["stage": now, "thermal": ProcessInfo.processInfo.thermalState.rawValue]) }
            }
        }
        defer { watch.cancel() }
        let start = Date()
        do {
            let output = try await VideoFilter.export(source, look: look, intensity: intensity, forceReencode: true, inFlight: inFlight) { trace.note($0) }.url
            let seconds = Date().timeIntervalSince(start)
            let info = try await VideoFilter.info(source)
            entry["seconds"] = seconds
            entry["speed_x_realtime"] = info.duration / seconds
            entry["output_mb"] = Double((try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1_048_576
            entry["output"] = output
        } catch {
            entry["error"] = String(describing: error)
        }
        let after = deviceCPU()
        entry["device_cpu_busy_pct"] = 100 * (after.busy - device.busy) / max(after.total - device.total, 1)
        entry["own_cpu_seconds"] = ownCPUSeconds() - own
        entry["thermal_end"] = ProcessInfo.processInfo.thermalState.rawValue
        entry["footprint_mb"] = footprintMB()
        entry["footprint_peak_mb"] = trace.peak
        entry["trace"] = trace.samples
        return entry
    }

    /// Every `verify-*` clip three ways: no look, a look at zero strength (the render path alone), and a look.
    private static func verify(looks: [FilterLook], log: Log) async {
        guard let documents, let look = looks.first(where: { $0.id == lookID }),
              let files = try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil) else { return }
        for source in files.filter({ $0.lastPathComponent.hasPrefix("verify-") }).sorted(by: { $0.path < $1.path }) {
            let stem = source.deletingPathExtension().lastPathComponent
            let ways: [(String, FilterLook?, Double)] = [("plain", nil, 1), ("zero", look, 0), ("look", look, 1)]
            for (way, chosen, intensity) in ways {
                var entry = await measure(source, look: chosen, intensity: intensity)
                entry["trace"] = nil
                if let output = entry.removeValue(forKey: "output") as? URL {
                    let kept = documents.appendingPathComponent("out-\(stem)-\(way).mov")
                    try? FileManager.default.removeItem(at: kept)
                    try? FileManager.default.moveItem(at: output, to: kept)
                }
                log.add("\(stem)-\(way)", entry)
            }
        }
    }

    /// Cancels at several moments of an export, then exports once more to show the app still works.
    private static func cancel(looks: [FilterLook], log: Log) async {
        guard let documents, let look = looks.first(where: { $0.id == lookID }) else { return }
        let names = ["bench-4k.mov"] + ((try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? [])
            .filter { $0.hasPrefix("verify-") && $0.contains("audio") }.sorted()
        for name in names {
            let source = documents.appendingPathComponent(name)
            for delay in [0.0, 0.3, 1.0, 3.0, 5.0] {
                let export = Task { try await VideoFilter.export(source, look: look, forceReencode: true) }
                try? await Task.sleep(for: .seconds(delay))
                let start = Date()
                export.cancel()
                let result = await export.result
                var entry: [String: Any] = ["stop_ms": Date().timeIntervalSince(start) * 1000, "footprint_mb": footprintMB()]
                switch result {
                case .success(let output):
                    entry["result"] = "finished before the cancel"
                    ExportFiles.discard(output.url)
                case .failure(let error):
                    entry["result"] = String(describing: error)
                }
                entry["left_behind"] = ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? [])
                    .filter { $0.hasPrefix(ExportFiles.folderPrefix) }
                log.add("cancel_\(name)_at_\(delay)", entry)
            }
            var after = await measure(source, look: look)
            if let output = after.removeValue(forKey: "output") as? URL { ExportFiles.discard(output) }
            after["trace"] = nil
            log.add("after_cancel_\(name)", after)
        }
    }

    /// The conversion on real log clips: on its own, doing nothing, and under a look, plus a preview frame to hold against the file.
    private static func dlog(looks: [FilterLook], log: Log) async {
        guard let documents, let look = looks.first(where: { $0.id == lookID }), let conversion = DLogConversion.action6,
              let files = try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil) else { return }
        for source in files.filter({ $0.lastPathComponent.hasPrefix("verify-dlog") }).sorted(by: { $0.path < $1.path }) {
            let stem = source.deletingPathExtension().lastPathComponent
            let ways: [(String, FilterLook?, DLogConversion)] = [("conv", nil, conversion), ("still", nil, .identity), ("conv-look", look, conversion)]
            for (way, chosen, step) in ways {
                var entry: [String: Any] = ["thermal_start": ProcessInfo.processInfo.thermalState.rawValue]
                let start = Date()
                do {
                    let output = try await VideoFilter.export(source, look: chosen, conversion: step, forceReencode: true).url
                    entry["seconds"] = Date().timeIntervalSince(start)
                    entry["output_mb"] = Double((try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) / 1_048_576
                    let kept = documents.appendingPathComponent("out-\(stem)-\(way).mov")
                    try? FileManager.default.removeItem(at: kept)
                    try? FileManager.default.moveItem(at: output, to: kept)
                } catch {
                    entry["error"] = String(describing: error)
                }
                entry["footprint_mb"] = footprintMB()
                entry["thermal_end"] = ProcessInfo.processInfo.thermalState.rawValue
                log.add("dlog_\(stem)_\(way)", entry)
            }
            if let plain = looks.first, let composition = try? await VideoFilter.previewComposition(source, look: plain, conversion: conversion) {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
                generator.videoComposition = composition
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                if let frame = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image,
                   let data = CIContext().pngRepresentation(of: CIImage(cgImage: frame), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.itur_709)!) {
                    try? data.write(to: documents.appendingPathComponent("out-\(stem)-preview.png"))
                }
            }
        }
    }

    /// One frame through the preview path, for holding against the saved files on a Mac.
    private static func previewMatch(looks: [FilterLook], log: Log) async {
        guard let documents, let plain = looks.first, let look = looks.first(where: { $0.id == lookID }) else { return }
        for name in ["verify-dlog-0039.mp4", "verify-hevc-audio.mov", "verify-h264-audio.mov", "verify-sdr10.mov"] {
            let source = documents.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let stem = source.deletingPathExtension().lastPathComponent
            let isLog = name.contains("dlog")
            var ways: [(String, AVVideoComposition?)] = [("none", nil)]
            ways.append(("original", try? await VideoFilter.previewComposition(source, look: plain)))
            ways.append(("look", try? await VideoFilter.previewComposition(source, look: look)))
            if isLog { ways.append(("conv", try? await VideoFilter.previewComposition(source, look: plain, conversion: DLogConversion.action6))) }
            for (way, composition) in ways {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
                generator.appliesPreferredTrackTransform = true
                generator.videoComposition = composition
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                guard let frame = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image else { continue }
                let bytes = frame.bytesPerRow * frame.height
                log.add("preview_\(stem)_\(way)", ["space": frame.colorSpace?.name as String? ?? "?", "bits": frame.bitsPerComponent, "w": frame.width, "bytes": bytes])
                // The frame's own stored values, with nothing converting them on the way out.
                if let destination = CGImageDestinationCreateWithURL(documents.appendingPathComponent("pv-\(stem)-\(way).png") as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(destination, frame, nil)
                    CGImageDestinationFinalize(destination)
                }
            }
        }
    }

    /// A good movie, a photo, a missing file and a broken one together, the same with Original, and a batch cancelled partway.
    private static func batch(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        guard let documents, let look = looks.first(where: { $0.id == lookID }), let plain = looks.first else { return }
        let manager = FileManager.default
        let broken = manager.temporaryDirectory.appendingPathComponent("broken.mov")
        try? Data(repeating: 7, count: 4096).write(to: broken)
        let sources = [documents.appendingPathComponent("verify-h264-audio.mov"), documents.appendingPathComponent("bench-12mp.jpg"),
                       documents.appendingPathComponent("nothing.mov"), broken, documents.appendingPathComponent("verify-hevc-audio.mov"),
                       documents.appendingPathComponent("verify-h264-audio.mov")]
        for (name, chosen) in [("batch_look", look), ("batch_original", plain)] {
            let meter = Trace()
            let start = Date()
            var entry: [String: Any] = [:]
            do {
                let result = try await BatchExport.run(sources, look: chosen, intensity: 1, usesFaces: true, engine: engine) { meter.note($0) }
                entry["saved"] = result.saved.map { "\($0.lastPathComponent) \((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)" }
                entry["failed"] = result.failed
                entry["failures"] = result.failures.map { "\($0.name): \($0.reason)" }
            } catch {
                entry["error"] = String(describing: error)
            }
            entry["seconds"] = Date().timeIntervalSince(start)
            entry["sources_intact"] = sources.map { manager.fileExists(atPath: $0.path) }
            log.add(name, entry)
        }
        let run = Task { try await BatchExport.run([documents.appendingPathComponent("bench-4k.mov"), documents.appendingPathComponent("verify-hevc-audio.mov")],
                                                   look: look, intensity: 1, usesFaces: true, engine: engine) { _ in } }
        try? await Task.sleep(for: .seconds(2))
        let start = Date()
        run.cancel()
        let result = await run.result
        var entry: [String: Any] = ["stop_ms": Date().timeIntervalSince(start) * 1000]
        if case .failure(let error) = result { entry["result"] = String(describing: error) } else { entry["result"] = "finished before the cancel" }
        entry["left_behind"] = ((try? manager.contentsOfDirectory(atPath: manager.temporaryDirectory.path)) ?? []).filter { $0.hasPrefix("batch-") || $0.hasPrefix(ExportFiles.folderPrefix) }
        log.add("batch_cancel", entry)
    }

    /// Whether the system's hardware encoder takes these jobs, and every encoder there is to fall back on.
    private static func encoders(log: Log) {
        var list: CFArray?
        VTCopyVideoEncoderList(nil, &list)
        log.add("encoder_list", ((list as? [[String: Any]]) ?? []).map { encoder -> [String: Any] in
            ["id": encoder[kVTVideoEncoderList_EncoderID as String] as? String ?? "",
             "codec": fourCC(encoder[kVTVideoEncoderList_CodecType as String] as? UInt32 ?? 0),
             "hardware": encoder[kVTVideoEncoderList_IsHardwareAccelerated as String] as? Bool ?? false]
        })
        let jobs: [(String, CMVideoCodecType, OSType)] = [
            ("h264_8", kCMVideoCodecType_H264, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            ("hevc_8", kCMVideoCodecType_HEVC, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            ("hevc_10", kCMVideoCodecType_HEVC, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange),
        ]
        for (name, codec, format) in jobs {
            var session: VTCompressionSession?
            let attributes = [kCVPixelBufferPixelFormatTypeKey as String: format] as CFDictionary
            let status = VTCompressionSessionCreate(allocator: nil, width: 3840, height: 2160, codecType: codec, encoderSpecification: nil,
                                                    imageBufferAttributes: attributes, compressedDataAllocator: nil, outputCallback: nil,
                                                    refcon: nil, compressionSessionOut: &session)
            var entry: [String: Any] = ["status": Int(status)]
            if let session {
                var flag: Unmanaged<CFBoolean>?
                let read = VTSessionCopyProperty(session, key: kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder,
                                                 allocator: nil, valueOut: &flag)
                entry["read_status"] = Int(read)
                entry["using_hardware"] = flag.map { CFBooleanGetValue($0.takeRetainedValue()) } ?? "unknown"
                VTCompressionSessionInvalidate(session)
            }
            log.add("encoder_\(name)", entry)
        }
    }

    private static func fourCC(_ code: UInt32) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((code >> $0) & 255) }, encoding: .ascii) ?? ""
    }

    private static func parse(log: Log) {
        log.add("parse_looks_runs_ms", (0..<3).map { _ in timed { _ = FilterEngine.loadLooks() } })
    }

    // MARK: Import

    /// A real pick, step by step, in `import-timing.json`. The picker path calls `importBegin` when an item is chosen.
    nonisolated(unsafe) private static var importStart = Date()
    nonisolated(unsafe) private static var importLast = Date()
    nonisolated(unsafe) private static var importSteps: [[String: Any]] = []
    private static let importLock = NSLock()

    static func importBegin() {
        importLock.withLock {
            importStart = Date()
            importLast = importStart
            importSteps = []
        }
    }

    static func importMark(_ step: String) {
        importLock.withLock {
            let now = Date()
            importSteps.append(["step": step, "ms": now.timeIntervalSince(importLast) * 1000, "since_pick_ms": now.timeIntervalSince(importStart) * 1000])
            importLast = now
            guard let documents, let data = try? JSONSerialization.data(withJSONObject: ["steps": importSteps], options: [.prettyPrinted]) else { return }
            try? data.write(to: documents.appendingPathComponent("import-timing.json"))
        }
    }

    /// The same steps without a picker, so they can run with nobody touching the phone.
    private static func importSteps(looks: [FilterLook], engine: FilterEngine, log: Log) async {
        guard let documents else { return }
        let manager = FileManager.default
        for name in ["bench-4k.mov", "bench-soak.mov", "verify-hlg10.mov"] {
            let source = documents.appendingPathComponent(name)
            guard manager.fileExists(atPath: source.path) else { continue }
            var entry: [String: Any] = [:]
            let copied = manager.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).mov")
            let moved = manager.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).mov")
            let room = freeBytes()
            entry["copy_ms"] = timed { try? manager.copyItem(at: source, to: copied) }
            entry["copy_used_mb"] = Double(room - freeBytes()) / 1_048_576
            entry["move_ms"] = timed { try? manager.moveItem(at: copied, to: moved) }
            for side in [1800.0, 640.0] {
                var poster: Data?
                entry["poster_\(Int(side))_ms"] = await timedAsync { poster = try? await VideoFilter.poster(moved, side: side) }
                entry["poster_\(Int(side))_kb"] = (poster?.count ?? 0) / 1024
                guard let poster else { continue }
                var loaded: FilterEngine.Photo?
                entry["engine_load_\(Int(side))_ms"] = await timedAsync { loaded = await engine.load(poster) }
                if let loaded {
                    entry["thumbnails_\(Int(side))_ms"] = await timedAsync {
                        for look in looks { _ = await engine.thumbnail(loaded, look: look)?.cgImage?.dataProvider?.data }
                    }
                }
            }
            entry["info_ms"] = await timedAsync { _ = try? await VideoFilter.info(moved) }
            let played = await firstPlay(moved)
            if let ready = played.ready { entry["player_ready_ms"] = ready }
            if let moving = played.moving { entry["player_moving_ms"] = moving }
            try? manager.removeItem(at: moved)
            log.add("import_\(name)", entry)
        }
    }

    /// How long a fresh player takes from nothing to ready, and to playing.
    @MainActor private static func firstPlay(_ url: URL) async -> (ready: Double?, moving: Double?) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        let start = Date()
        player.play()
        var ready: Double?, moving: Double?
        while Date().timeIntervalSince(start) < 15 {
            if ready == nil, item.status == .readyToPlay { ready = Date().timeIntervalSince(start) * 1000 }
            if player.timeControlStatus == .playing, item.currentTime().seconds > 0 {
                moving = Date().timeIntervalSince(start) * 1000
                break
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        player.pause()
        return (ready, moving)
    }

    private static func freeBytes() -> Int64 {
        let values = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }

    // MARK: Helpers

    private static var documents: URL? { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first }

    private static func timed(_ work: () -> Void) -> Double {
        let start = Date()
        work()
        return Date().timeIntervalSince(start) * 1000
    }

    private static func timedAsync(_ work: () async -> Void) async -> Double {
        let start = Date()
        await work()
        return Date().timeIntervalSince(start) * 1000
    }

    /// Time the whole phone has spent working, every process included.
    private static func deviceCPU() -> (busy: Double, total: Double) {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }
        let user = Double(info.cpu_ticks.0), system = Double(info.cpu_ticks.1), idle = Double(info.cpu_ticks.2), nice = Double(info.cpu_ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    private static func ownCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// Progress through one export: heat and pace every five seconds, and the most memory seen.
    private final class Trace: @unchecked Sendable {
        private let lock = NSLock()
        private let start = Date()
        private var last = -5.0
        private var movieSamples: [[String: Double]] = []
        private var highest = 0.0
        var samples: [[String: Double]] { lock.withLock { movieSamples } }
        var peak: Double { lock.withLock { highest } }

        func note(_ fraction: Double) {
            let footprint = FilterBench.footprintMB()
            let elapsed = Date().timeIntervalSince(start)
            lock.withLock {
                highest = max(highest, footprint)
                guard elapsed - last >= 5 else { return }
                last = elapsed
                movieSamples.append(["t": elapsed, "fraction": fraction, "thermal": Double(ProcessInfo.processInfo.thermalState.rawValue)])
            }
        }
    }

    /// Someone picking up the phone shows here, and that run can't be trusted.
    @MainActor private final class AppStateWatcher {
        private(set) var count = 0
        private var token: NSObjectProtocol?

        init() {
            token = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.count += 1 }
            }
        }
    }

    /// Rewritten after every stage, so a run that dies still leaves what it measured.
    private final class Log: @unchecked Sendable {
        private var values: [String: Any] = [:]
        func add(_ key: String, _ value: Any) {
            values[key] = value
            guard let documents = FilterBench.documents,
                  let data = try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys]) else { return }
            try? data.write(to: documents.appendingPathComponent("bench-result.json"))
        }
    }
}
#endif
