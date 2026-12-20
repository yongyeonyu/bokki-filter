@preconcurrency import AVFoundation
import CameraContracts
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// A real iPhone DNG kept outside the repository (see `RawDevelopTests`); the develop and stack tests are skipped without it.
private let realDNGPath = "/Volumes/photo/00_우리집앨범/[BD][20190810-11]장모님생신_청도/20190811_192217.dng"
private let hasRealDNG = FileManager.default.fileExists(atPath: realDNGPath)

private func json(_ fields: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: fields) }

private func camRecipe(key: String = "20261122101530.123", ev: Double = 0.8, rolloff: Double = 0.5,
                       engine: RawDevelopEngine = .bokkiMetalZero) -> RawDevelopRecipe {
    RawDevelopRecipe(author: .cam, captureKey: key, engine: engine.rawValue, exposureEV: ev, highlightRolloff: rolloff,
                     stackMode: "uniform3", stackedFrameCount: 3)
}

struct CameraCaptureLookTests {
    let base = "BOKKI CAM;lutApplied=0;lutIdentifier=shotguide-golden_years_film;lutIntensity=0.8;lutRecipeVersion=1;lutScope=full_frame"

    @MainActor @Test(arguments: [UTType.jpeg, UTType.heic])
    func photoRoundTrip(_ type: UTType) async throws {
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == "original" || $0.id == "shotguide-golden_years_film" }
        var options = PhotoFixture.Options()
        options.type = type
        options.captureComment = base
        let data = try PhotoFixture.make(options)
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(data)
        #expect(model.selected == "shotguide-golden_years_film")
        #expect(model.strength == 8)
        let photo = try #require(model.photo)
        let city = try #require(model.selectedLook)
        let output = try await model.engine.export(photo, look: city, intensity: model.intensity)
        defer { ExportFiles.discard(output) }
        let saved = try Data(contentsOf: output)
        let encoded = try #require(EncodedPhoto(saved))
        #expect(CaptureLook.photo(encoded.properties)?.state == .selection)
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(saved)
        #expect(model.selected == "original")
        // The processed PhotoKit export (PAIR1215) has one extra field compared with its original.
        options.captureComment = base.replacingOccurrences(of: "lutApplied=0", with: "lutApplied=1") + ";outputRole=processed"
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(try PhotoFixture.make(options))
        #expect(model.selected == "original")
        #expect(model.captureLook?.state == .rendered)
        model.selected = city.id
        #expect(model.captureStatus?.contains("Same look twice") == true)
        // Resize the already developed file to force a new encode without adding another look.
        model.selected = "original"
        let developed = try #require(model.photo)
        let resized = try await model.engine.export(developed, look: plainLook, maxLongEdge: 48)
        defer { ExportFiles.discard(resized) }
        let reopened = try Data(contentsOf: resized)
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(reopened)
        #expect(model.captureLook?.state == .rendered)
        #expect(model.selected == "original")
    }

    @MainActor @Test func projectDoesNotAdoptSourceChoice() async throws {
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == "original" || $0.id == "shotguide-golden_years_film" }
        var options = PhotoFixture.Options()
        options.captureComment = base
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
        try PhotoFixture.make(options).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await model.open(items: [.file(url)], restoringProject: true)
        #expect(model.photo != nil)
        #expect(model.captureLook == nil)
        #expect(model.selected == "original")
    }

    @MainActor @Test func movieRoundTrip() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 0.5
        spec.captureJSON = String(decoding: try JSONEncoder().encode(try #require(CaptureLook.fields(base))), as: UTF8.self)
        let input = try await TestClip.make(spec)
        defer { ExportFiles.discard(input) }
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == "original" || $0.id == "shotguide-golden_years_film" }
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(video: input)
        defer { model.closeVideo() }
        #expect(model.selected == "shotguide-golden_years_film")
        #expect(model.intensity == 0.8)
        let output = try await VideoFilter.export(input, look: model.selectedLook, intensity: model.intensity)
        defer { if !output.isOriginal { ExportFiles.discard(output.url) } }
        #expect(!output.isOriginal)
        let capture = await CaptureLook.movie(output.url)
        #expect(capture?.state == .selection)
        #expect(capture?.id == model.selected)
    }

    @Test func originalAndOutputAreDistinct() throws {
        let fields = try #require(CaptureLook.fields(base))
        let source = try #require(CaptureLook(fields: fields))
        #expect(source.state == .original)
        #expect(source.amount == 0.8)
        let copy = CaptureLook.outputComment(base)
        let original = base + ";outputRole=original;nativeOriginalPreserved=1;ISO=100"
        #expect(CaptureLook.outputComment(original) == copy + ";ISO=100")
        let kept = try #require(CaptureLook.fields(copy))
        #expect(CaptureLook(fields: kept)?.state == .selection)
        #expect(CaptureLook.outputComment(copy) == copy)
        let baked = base.replacingOccurrences(of: "lutApplied=0", with: "lutApplied=1")
        #expect(CaptureLook.outputComment(baked) == baked)
        #expect(CaptureLook.fields(baked).flatMap(CaptureLook.init(fields:))?.state == .rendered)
    }

    @Test func refusesAmbiguityAndUnsupportedVersions() throws {
        let fields = try #require(CaptureLook.fields(base))
        #expect(CaptureLook.fields(base + ";lutApplied=1") == nil)
        for (key, value) in [("lutIntensity", "-1"), ("lutIntensity", "nan"), ("lutIntensity", "1.1"),
                             ("lutIdentifier", "user-abc"), ("lutScope", "regions"), ("lutRecipeVersion", "2"),
                             ("lutApplied", "no"), ("outputRole", "processed")] {
            var invalid = fields
            invalid[key] = value
            #expect(CaptureLook(fields: invalid) == nil)
        }
    }

    @Test func movieRejectsDuplicateKeysEvenWhenEscaped() {
        #expect(CaptureLook.decodedFields(#"{"lutApplied":"0","lut\u0041pplied":"1"}"#) == nil)
        let valid = CaptureLook.decodedFields(#"{"time":"12:34","lutApplied":"0"}"#)
        #expect(valid?["time"] == "12:34")
    }

    @Test func conflictingCaptureKeysDoNotChooseALook() {
        var a = camRecipe()
        a.lutIdentifier = "shotguide-golden_years_film"
        var b = a
        b.lutIntensity = 0.25
        let key = a.captureKey
        let raw = RawRecipes.ImportEntry(id: "original", kind: .original, captureKey: key)
        let second = RawRecipes.ImportEntry(id: "second", kind: .original, captureKey: key)
        let first = RawRecipes.ImportEntry(id: "a", kind: .result, captureKey: key, recipe: a)
        let other = RawRecipes.ImportEntry(id: "b", kind: .result, captureKey: key, recipe: b)
        for input in [[raw, first, other], [raw, second, first]] {
            let plan = RawRecipes.plan(input)
            #expect(plan.leftOut.isEmpty)
            #expect(plan.recipes.isEmpty)
            #expect(plan.ambiguous == [key])
        }
        let book = RawRecipeBook()
        book.remember(a)
        book.remember(a)
        #expect(book.recipe(forKey: key)?.lutIdentifier == a.lutIdentifier)
        book.remember(b)
        #expect(book.recipe(forKey: key)?.lutIdentifier == nil)
    }

    @MainActor @Test func naturalResultNeverReappliesItsLook() async throws {
        var recipe = camRecipe()
        recipe.lutIdentifier = "shotguide-golden_years_film"
        recipe.lutIntensity = 0.7
        let payload = try #require(RawDevelopHandover.encoded(recipe))
        var fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
        fields["camFields"] = "sensor=example"
        var options = PhotoFixture.Options()
        options.captureComment = RawDevelopHandover.commentPrefix + String(decoding: json(fields), as: UTF8.self)
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == "original" || $0.id == recipe.lutIdentifier }
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(try PhotoFixture.make(options))
        #expect(model.selected == "original")
        #expect(model.captureLook?.state == .rendered)
        #expect(model.captureLook?.amount == 0.7)
        for key in ["v", "by", "lutAmount"] {
            var incomplete = fields
            incomplete.removeValue(forKey: key)
            let decoded = try RawRecipes.validated(json(incomplete)).get()
            #expect(CaptureLook.raw(decoded) == nil)
        }
    }

    @Test func onlyCameraRawRecipesOfferRestoration() {
        var recipe = camRecipe()
        #expect(CaptureLook.raw(recipe) == nil)
        recipe.lutIdentifier = "shotguide-quebec_autumn"
        recipe.lutIntensity = 0.65
        #expect(CaptureLook.raw(recipe)?.id == "shotguide-kyoto_film")
        #expect(CaptureLook.raw(recipe)?.amount == 0.65)
        recipe.author = .filter
        #expect(CaptureLook.raw(recipe) == nil)
    }

    @MainActor @Test func qrMovieRequiresInputAndReopensWithoutApplyingTwice() async throws {
        var spec = TestClip.Spec()
        spec.metadata = false // DJI footage, without a competing CAM capture record
        spec.slateQR = "BOKKI:1:A6:M:8:shotguide-golden_years_film"
        spec.seconds = 0.8
        spec.fps = 10
        spec.audio = false
        let input = try await TestClip.make(spec)
        defer { ExportFiles.discard(input) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let oldRoot = UserLooks.baseDirectory
        UserLooks.baseDirectory = folder
        defer {
            UserLooks.baseDirectory = oldRoot
            try? FileManager.default.removeItem(at: folder)
        }
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == "original" || $0.id == "shotguide-golden_years_film" }
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(video: input)
        defer { model.closeVideo() }
        let slate = try #require(model.lookSlate)
        #expect(slate.camera == .action && slate.isLog)
        #expect(model.selected == "shotguide-golden_years_film")
        #expect(model.intensity == 0.8)
        #expect(model.logConversion == nil)
        #expect(model.movieTrim == nil)
        #expect(model.slateTrimHint?.contains("Use Trim") == true)
        model.movieTrim = MovieTrim(start: 0.15, end: 0.75)
        #expect(model.slateTrimHint == "Check the first frame.")
        model.movieTrim = nil
        for destination in [SaveDestination.files, .photos, .share] {
            model.message = nil
            model.exportGate = { Issue.record("Missing LUT should stop export before purchase checks"); return false }
            await model.save(to: destination)
            #expect(model.message?.contains(slate.camera.file) == true)
            #expect(!model.exporting)
        }
        let cube = "LUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
        for camera in [OsmoSlate.Camera.pocket, .action] {
            let url = folder.appendingPathComponent(camera.downloadName)
            try cube.write(to: url, atomically: true, encoding: .utf8)
            if camera == .pocket {
                #expect(throws: UserLooks.ImportError.self) { try UserLooks.installInput(url, for: .action) }
                #expect(UserLooks.input(for: .action) == nil)
            }
            await model.importCube(url)
            #expect(UserLooks.input(for: camera) != nil)
            try (cube + "#BOKKI_BACK 1 0 0\n").write(to: url, atomically: true, encoding: .utf8)
            #expect(throws: UserLooks.ImportError.self) { try UserLooks.installInput(url, for: camera) }
            #expect(UserLooks.input(for: camera) != nil)
            #expect((model.logConversion != nil) == (camera == .action))
            #expect(model.selected == slate.city)
        }
        let conversion = try #require(model.manualLogConversion)
        let city = try #require(model.selectedLook)
        var options = BatchExport.ItemOptions(look: city, intensity: model.intensity, usesFaces: true,
                                               settings: ExportSettings(), usesReference: false, conversion: conversion)
        options.hasLookSlate = true
        let output = try await BatchExport.makeMovie(input, active: nil, options: options) { _ in }
        defer { if !output.isSource { ExportFiles.discard(output.url) } }
        #expect(!output.isSource)
        Attachment.record(Array(try Data(contentsOf: output.url)), named: "filter-consumed-qr.mov")
        let savedSlate = await OsmoSlate.read(output.url, start: .zero)
        #expect(savedSlate == nil)
        let note = await OsmoSlate.unappliedNote(output.url, detectedLog: false)
        #expect(note.contains("already processed"))
    }

    @Test func renderedMetadataKeepsIndependentMarkersOnly() async throws {
        let capture = AVMutableMetadataItem()
        capture.identifier = CaptureLook.key
        let fields = try #require(CaptureLook.fields(base + ";outputRole=original;nativeOriginalPreserved=1;ISO=100"))
        capture.value = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self) as NSString
        let reference = AVMutableMetadataItem()
        reference.identifier = AVMetadataIdentifier(rawValue: "mdta/com.bokki.colorreference")
        reference.value = "lens" as NSString
        let marked = OsmoSlate.markConsumed([capture, reference])
        let result = await CaptureLook.outputItems(marked)
        let item = try #require(result.first { $0.identifier == CaptureLook.key })
        let clean = await CaptureLook.movieFields(item)
        #expect(clean?["ISO"] == "100" && clean?["lutIdentifier"] == fields["lutIdentifier"])
        #expect(clean?["outputRole"] == nil && clean?["nativeOriginalPreserved"] == nil)
        #expect(clean?["lutRecipeVersion"] == nil && clean?["lutApplied"] == nil)
        let unique = await CaptureLook.outputItems(marked + [capture])
        #expect(unique.count == 2 && unique.contains { $0.identifier == reference.identifier })
        #expect(!OsmoSlate.permitsScan(unique))
        #expect(!unique.contains { $0.identifier == CaptureLook.key })
    }

    @Test func conflictingMarkersNeverTriggerAScan() async throws {
        let one = try #require(OsmoSlate.markConsumed([]).first)
        let zero = AVMutableMetadataItem()
        zero.identifier = one.identifier
        zero.value = "0" as NSString
        #expect(OsmoSlate.permitsScan([]))
        #expect(!OsmoSlate.permitsScan([zero, one]))
        #expect(!OsmoSlate.permitsScan([one, zero]))
        #expect(!OsmoSlate.permitsScan([zero]))
        let bad = AVMutableMetadataItem()
        bad.identifier = CaptureLook.key
        #expect(!OsmoSlate.permitsScan([bad]))
        for items in [nil, [one, zero], [zero], [bad], [one, bad]] as [[AVMetadataItem]?] {
            let note = await OsmoSlate.unappliedNote(items, detectedLog: false)
            #expect(note.contains("verify") && !note.contains("already processed"))
        }
        let missing = await OsmoSlate.unappliedNote([], detectedLog: false)
        let log = await OsmoSlate.unappliedNote([], detectedLog: true)
        #expect(missing.contains("white border") && log.contains("Apple Log"))
    }

    @Test func adaptiveQRIsExplicitAndNormalOnly() throws {
        #expect(OsmoSlate.adaptiveCities.count == 5)
        for id in OsmoSlate.adaptiveCities {
            for camera in ["P3", "A6"] {
                for level in 1...10 {
                    let payload = "BOKKI:2:\(camera):N:\(level):\(id)"
                    let card = try #require(OsmoSlate(payload))
                    #expect(card.adaptive && card.payload == payload)
                    #expect(OsmoSlate("BOKKI:2:\(camera):M:\(level):\(id)") == nil)
                }
                #expect(OsmoSlate("BOKKI:2:\(camera):N:0:\(id)") == nil)
                #expect(OsmoSlate("BOKKI:1:\(camera):N:0:\(id)")?.adaptive == false)
            }
        }
        for value in ["2:P3:N:8:shotguide-kyoto_film", "2:P3:N:8:shotguide-lisbon_polaroid",
                      "3:P3:N:8:shotguide-otaru_snow", "2:A6:N:08:shotguide-otaru_snow"] {
            #expect(OsmoSlate("BOKKI:" + value) == nil)
        }
    }

    @MainActor @Test(.serialized, arguments: OsmoSlate.adaptiveCities.sorted(), ["P3", "A6"])
    func adaptiveMovieReopensWithItsEditAndDoesNotRescan(city: String, camera: String) async throws {
        var spec = TestClip.Spec()
        spec.metadata = false
        spec.slateQR = "BOKKI:2:\(camera):N:8:\(city)"
        spec.seconds = 1
        spec.fps = 10
        spec.audio = false
        let input = try await TestClip.make(spec)
        defer { ExportFiles.discard(input) }
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks().filter { $0.id == city }
        model.handover = Handover(readsLookSlate: true)
        _ = await model.open(video: input)
        defer { model.closeVideo() }
        #expect(model.lookSlate?.payload == spec.slateQR)
        #expect(!model.usesFaces)
        #expect(model.intensity == 0.8 && model.slateStatus?.contains("Adaptive") == true)
        let look = try #require(model.selectedLook)
        #expect(look.adaptsScene(intensity: 0.8, isHDR: false))
        model.strength = 6
        model.usesFaces = true
        let state = model.currentProjectState()
        var project = ProjectFile(name: "QR", savedAt: Date(), items: [.init(kind: .file, file: "item-0.mov", isMovie: true)],
            position: 0, lookID: state.lookID, strength: state.strength, usesFaces: state.usesFaces, light: .off,
            movie: state.movie, adaptiveSeoul: state.adaptiveSeoul, sceneVersion: state.sceneVersion)
        let data = try JSONEncoder().encode(project)
        let checked = try #require(Projects.sanitized(try JSONDecoder().decode(ProjectFile.self, from: data)))
        model.configureScenes(.legacy)
        model.lookSlate = nil
        model.strength = 1
        model.usesFaces = false
        await model.applyProjectState(checked)
        #expect(model.usesFaces)
        #expect(model.strength == 6 && model.lookSlate?.payload == spec.slateQR)
        let restored = try #require(model.selectedLook)
        #expect(restored.adaptsScene(intensity: model.intensity, isHDR: false))
        project.movie?.convertsLog = true
        #expect(Projects.sanitized(project) == nil)
        var options = BatchExport.ItemOptions(look: restored, intensity: model.intensity, usesFaces: false,
            settings: ExportSettings(), usesReference: false, conversion: nil)
        options.hasLookSlate = model.lookSlate != nil
        let output = try await BatchExport.makeMovie(input, active: nil, options: options) { _ in }
        defer { if !output.isSource { ExportFiles.discard(output.url) } }
        #expect(!output.isSource)
        let again = await OsmoSlate.read(output.url, start: .zero)
        #expect(again == nil)
        let note = await OsmoSlate.unappliedNote(output.url, detectedLog: false)
        #expect(note.contains("already processed"))
    }

    @Test func slateAndCameraFilenames() {
        #expect(OsmoSlate("BOKKI:1:P3:M:8:shotguide-lisbon_polaroid")?.city == "shotguide-porto_film")
        let name = "DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube"
        #expect(OsmoSlate.Camera.action.accepts(name))
        #expect(!OsmoSlate.Camera.pocket.accepts(name))
        #expect(!OsmoSlate.Camera.action.accepts(name + ".cube"))
        for level in [0, 8, 10] {
            let slate = OsmoSlate("BOKKI:1:P3:M:\(level):shotguide-golden_years_film")
            #expect(slate?.strength == level)
        }
        #expect(OsmoSlate("BOKKI:1:A6:N:11:shotguide-golden_years_film") == nil)
        #expect(OsmoSlate.Camera.pocket.accepts("DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube"))
        #expect(!OsmoSlate.Camera.action.accepts("Pocket3-DLogM-709.cube"))
    }
}

struct RawRecipeParsingTests {
    @Test func acceptsWhatBokkiCamWrites() throws {
        let data = try #require(RawDevelopHandover.encoded(camRecipe()))
        let recipe = try RawRecipes.validated(data).get()
        #expect(recipe == camRecipe())
        let comment = try #require(RawDevelopHandover.comment(for: camRecipe()))
        #expect(try RawRecipes.validated(comment: comment)?.get() == camRecipe())
    }

    @Test func aCommentThatIsNotARecipeIsNoRecipe() {
        #expect(RawRecipes.validated(comment: nil) == nil)
        #expect(RawRecipes.validated(comment: "Shot on a phone") == nil)
        #expect(RawRecipes.validated(comment: RawDevelopHandover.commentPrefix + "{not json") == .failure(.unreadable))
    }

    @Test func refusesVersionsItDoesNotKnow() {
        let base: [String: Any] = ["engine": "bokkiMetalZero"]
        #expect(RawRecipes.validated(json(base.merging(["v": 2]) { $1 })) == .failure(.newerVersion(2)))
        #expect(RawRecipes.validated(json(base.merging(["v": 0]) { $1 })) == .failure(.badVersion))
        #expect(RawRecipes.validated(json(base.merging(["v": 1.5]) { $1 })) == .failure(.badVersion))
        #expect(RawRecipes.validated(json(base.merging(["v": "1"]) { $1 })) == .failure(.badVersion))
        #expect((try? RawRecipes.validated(json(base.merging(["v": 1]) { $1 })).get()) != nil)
        #expect(RawRecipes.Rejection.newerVersion(2).text.contains("newer"))
    }

    @Test func refusesUnknownNamesAndNumbersOutsideTheirRange() {
        #expect(RawRecipes.validated(json([:])) == .failure(.unreadable), "the engine is required")
        #expect(RawRecipes.validated(json(["engine": "warp"])) == .failure(.unknownEngine("warp")))
        #expect(RawRecipes.validated(json(["engine": "appleCIRAW", "stack": "nine"])) == .failure(.unknownStack("nine")))
        let cases: [(String, Any)] = [("ev", 50), ("ev", -9), ("rolloff", 2), ("grain", -0.1), ("lutAmount", 1.5), ("frames", 0),
                                      ("frames", 17), ("frames", 2.5), ("ev", "high"), ("rolloff", true)]
        for (key, value) in cases {
            #expect(RawRecipes.validated(json(["engine": "bokkiMetalZero", key: value])) == .failure(.outOfRange(key)), "\(key) \(value)")
        }
        #expect(RawRecipes.validated(json(["engine": "bokkiMetalZero", "key": String(repeating: "1", count: 65)])) == .failure(.outOfRange("key")))
        #expect(RawRecipes.validated(json(["engine": "bokkiMetalZero", "by": "someone"])) == .failure(.unreadable))
        #expect(RawRecipes.validated(Data("[1,2]".utf8)) == .failure(.unreadable))
        #expect(RawRecipes.validated(Data(repeating: 32, count: RawRecipes.maximumBytes + 1)) == .failure(.tooLarge))
    }

    @Test func unknownKeysFromANewerAppOfTheSameVersionAreSkipped() throws {
        let recipe = try RawRecipes.validated(json(["v": 1, "engine": "appleCIRAW", "ev": -1.25, "tint": 3])).get()
        #expect(recipe.engine == "appleCIRAW" && recipe.exposureEV == -1.25 && recipe.highlightRolloff == 0.5)
    }

    @Test func recipeBecomesDevelopValues() {
        let metal = RawRecipes.params(from: camRecipe(ev: 1.1, rolloff: 0.5))
        #expect(metal.engine == .bokkiMetalZero)
        #expect(metal.baseEV == 1.1 && metal.exposure == nil)
        #expect(abs(metal.boostAmount - 0.175) < 0.0001, "the shoulder is the RAW slider spread over its range")
        #expect(abs(metal.rolloffStrength - 0.5) < 0.0001)

        let apple = RawRecipes.params(from: camRecipe(ev: -0.4, rolloff: 0, engine: .appleCIRAW))
        #expect(apple.engine == .appleCIRAW && apple.baseEV == -0.4)
        #expect(apple.boostAmount == RawDevelopParams.defaultBoost, "Apple's path keeps the app's boost")
        #expect(!FilterEngine.keepsRawFile(metal), "a RAW opened with a recipe saves as it is shown")
    }

    @Test func theSliderRoundTripsThroughARecipe() throws {
        var params = RawDevelopParams.standard
        params.boostAmount = 0.28
        let written = RawRecipes.recipe(engine: .bokkiMetalZero, params: params, exposureEV: 0.62, captureKey: "20261201090000",
                                        stack: (.hdrBracket3, 3), lookID: "shotguide-tokyo_street", lookAmount: 0.7)
        #expect(written.author == .filter && written.stackMode == "hdrBracket3" && written.stackedFrameCount == 3)
        #expect(written.lutIdentifier == "shotguide-tokyo_street" && written.lutIntensity == 0.7)
        let comment = try #require(RawDevelopHandover.comment(for: written))
        let back = try #require(try RawRecipes.validated(comment: comment)?.get())
        let reopened = RawRecipes.params(from: back)
        #expect(abs(reopened.boostAmount - 0.28) < 0.0001)
        #expect(abs((reopened.baseEV ?? 0) - 0.62) < 0.0001)

        let apple = RawRecipes.recipe(engine: .appleCIRAW, params: .standard, exposureEV: nil, captureKey: "")
        #expect(apple.highlightRolloff == 0 && apple.exposureEV == 0 && apple.stackMode == "off")
    }

    @Test func baseExposureIsClampedAndKeptByProjects() {
        var params = RawDevelopParams.standard
        params.baseEV = 40
        #expect(params.clamped.baseEV == 8)
        params.baseEV = .nan
        #expect(params.clamped.baseEV == nil)
        #expect(RawDevelopParams.standard.baseEV == nil && FilterEngine.keepsRawFile(.standard))
    }
}

struct RawKindTests {
    private let exif: [String: Any] = [
        kCGImagePropertyExifDateTimeOriginal as String: "2026:11:22 10:15:30",
        kCGImagePropertyExifSubsecTimeOriginal as String: "123",
        kCGImagePropertyExifExposureTime as String: 0.01,
        kCGImagePropertyExifISOSpeedRatings as String: [200],
        kCGImagePropertyExifFNumber as String: 2.0,
    ]

    private func properties(comment: String? = nil) -> [String: Any] {
        var exif = exif
        if let comment { exif[kCGImagePropertyExifUserComment as String] = comment }
        return [kCGImagePropertyExifDictionary as String: exif, kCGImagePropertyPixelWidth as String: 4032,
                kCGImagePropertyPixelHeight as String: 3024]
    }

    @Test func aDNGIsAnOriginalAndCarriesNoRecipe() {
        let comment = RawDevelopHandover.comment(for: camRecipe())
        let facts = RawRecipes.facts(type: "com.adobe.raw-image", filename: "IMG_0001.DNG", properties: properties(comment: comment))
        #expect(facts.kind == .original)
        #expect(facts.recipe == nil, "a comment on a RAW is not taken as its recipe")
        #expect(facts.captureKey == "20261122101530.123")
        #expect(facts.width == 4032 && facts.height == 3024)
        #expect(abs((facts.exposure ?? 0) - 0.01 * 2 / 4) < 1e-9)
    }

    @Test func aResultIsKnownByTypeAndBringsItsRecipe() {
        let comment = RawDevelopHandover.comment(for: camRecipe())
        let heic = RawRecipes.facts(type: "public.heic", filename: "source-1.heic", properties: properties(comment: comment))
        #expect(heic.kind == .result)
        #expect(heic.recipe == .success(camRecipe()))
        let plain = RawRecipes.facts(type: "public.jpeg", filename: "a.jpg", properties: properties())
        #expect(plain.kind == .result && plain.recipe == nil)
        let broken = RawRecipes.facts(type: "public.jpeg", filename: "a.jpg",
                                      properties: properties(comment: RawDevelopHandover.commentPrefix + "{\"engine\":\"x\"}"))
        #expect(broken.recipe == .failure(.unknownEngine("x")))
    }

    @Test func otherRawsAreOriginalsAndOtherFilesAreNeither() {
        #expect(RawRecipes.facts(type: "com.canon.cr3-raw-image", filename: "a.cr3", properties: [:]).kind == .original)
        #expect(RawRecipes.facts(type: "public.png", filename: "a.png", properties: [:]).kind == .other)
        #expect(RawRecipes.facts(at: URL(fileURLWithPath: "/tmp/IMG_0001.bokki.json")).kind == .recipe)
    }

    @Test func captureTimeKeepsTheSubsecond() throws {
        let a = try #require(RawRecipes.captureDate(dateTimeOriginal: "2026:11:22 10:15:30", subsecond: "250"))
        let b = try #require(RawRecipes.captureDate(dateTimeOriginal: "2026:11:22 10:15:30", subsecond: nil))
        #expect(abs(a.timeIntervalSince(b) - 0.25) < 0.0001)
        #expect(RawRecipes.captureDate(dateTimeOriginal: "yesterday", subsecond: nil) == nil)
    }

    @Test func aResultWhoseRawIsInTheImportIsLeftOut() {
        let paired = camRecipe(key: "20261122101530.1")
        let lonely = camRecipe(key: "20261122111111")
        let entries: [RawRecipes.ImportEntry] = [
            .init(id: "dng", kind: .original, captureKey: "20261122101530.1"),
            .init(id: "heic", kind: .result, captureKey: "20261122101530.1", recipe: paired),
            .init(id: "other-heic", kind: .result, captureKey: "20261122111111", recipe: lonely),
            .init(id: "photo", kind: .result, captureKey: "20261122101530.1"),
        ]
        let plan = RawRecipes.plan(entries)
        #expect(plan.leftOut == ["heic"], "a result with no RAW here stays, and so does a photo with no recipe")
        #expect(plan.recipes == [paired, lonely])
        #expect(RawRecipes.plan([.init(id: "dng", kind: .original, captureKey: ""),
                                 .init(id: "heic", kind: .result, captureKey: "", recipe: camRecipe(key: ""))]).leftOut.isEmpty)
        #expect(RawRecipes.leftOutText(1).hasPrefix("1 developed copy was left out"))
        #expect(RawRecipes.leftOutText(2).hasPrefix("2 developed copies were left out"))
    }

    @Test func theBookKeepsUsableRecipesByKey() {
        let book = RawRecipeBook()
        book.remember(camRecipe(key: ""))
        var odd = camRecipe(key: "1")
        odd.engine = "warp"
        book.remember(odd)
        #expect(book.all.isEmpty)
        book.remember(camRecipe(key: "1", ev: 0.1))
        book.remember(camRecipe(key: "1", ev: 0.2))
        #expect(book.all.count == 1 && book.recipe(forKey: "1")?.exposureEV == 0.2)
        for i in 0..<(RawRecipeBook.limit + 5) { book.remember(camRecipe(key: "k\(i)")) }
        #expect(book.all.count == RawRecipeBook.limit && book.recipe(forKey: "1") == nil)
    }

    @Test func sideFilesAreLearntNotOpened() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sidecar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appendingPathComponent("IMG_0001.bokki.json")
        try #require(RawDevelopHandover.encoded(camRecipe(key: "42"))).write(to: good)
        let bad = folder.appendingPathComponent("IMG_0002.BOKKI.JSON")
        try json(["engine": "bokkiMetalZero", "ev": 99]).write(to: bad)
        let raw = folder.appendingPathComponent("IMG_0001.dng")
        try Data("x".utf8).write(to: raw)
        let book = RawRecipeBook()
        let taken = EditorModel.takeRecipeSidecars([good, raw, bad], into: book)
        #expect(taken.rest == [raw])
        #expect(book.recipe(forKey: "42") != nil)
        #expect(taken.note == RawRecipes.Rejection.outOfRange("ev").text)
        #expect(EditorModel.sidecarStem(good) == "img_0001" && EditorModel.sidecarStem(raw) == "img_0001")
        #expect(EditorModel.takeRecipeSidecars([raw], into: book).note == nil)
    }

    @Test func projectsKeepOnlyUsableRecipes() throws {
        var odd = camRecipe(key: "2")
        odd.stackMode = "nine"
        let file = ProjectFile(name: "Raw", savedAt: Date(),
                               items: [ProjectFile.Item(kind: .file, file: "item-0.dng", libraryID: nil, isMovie: false)],
                               position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil,
                               rawRecipes: [camRecipe(key: "1"), odd, camRecipe(key: "")])
        let clean = try #require(Projects.sanitized(file))
        #expect(clean.rawRecipes == [camRecipe(key: "1")])
        let encoded = try JSONEncoder().encode(clean)
        #expect(try JSONDecoder().decode(ProjectFile.self, from: encoded).rawRecipes == [camRecipe(key: "1")])
        #expect(EditorModel.projectRecipes([]) == nil)
        let many = (0..<(ProjectFile.recipeLimit + 3)).map { camRecipe(key: "\($0)") }
        #expect(EditorModel.projectRecipes(many)?.first?.captureKey == "3")
    }
}

struct RawStackingTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func frame(_ id: String, _ seconds: Double?, width: Int = 4032, exposure: Double? = 0.005) -> RawStacking.Frame {
        RawStacking.Frame(id: id, width: width, height: 3024, captured: seconds.map { t0.addingTimeInterval($0) }, exposure: exposure)
    }

    @Test func takesFramesOfTheSameBurstNearestFirst() {
        let reference = frame("ref", 0)
        let others = [frame("far", 5), frame("b", 0.9), frame("a", -0.3), frame("small", 0.1, width: 1000), frame("c", 1.5),
                      frame("d", 1.8), frame("undated", nil)]
        let chosen = RawStacking.selection(reference: reference, others: others).map(\.id)
        #expect(chosen == ["ref", "a", "b", "c"], "the reference first, at most four, no other size, nothing out of the window")
    }

    @Test func offersNothingWithoutASecondFrame() {
        #expect(RawStacking.selection(reference: frame("ref", 0), others: [frame("far", 9)]).isEmpty)
        #expect(RawStacking.selection(reference: frame("ref", nil), others: [frame("a", 0.1)]).isEmpty, "no time, no burst")
        #expect(RawStacking.selection(reference: frame("ref", 0), others: [frame("ref", 0.1)]).isEmpty, "never itself")
    }

    @Test func bracketStopsComeFromTheExposure() {
        let frames = [frame("0", 0, exposure: 0.01), frame("1", 0.1, exposure: 0.0025), frame("2", 0.2, exposure: 0.02),
                      frame("3", 0.3, exposure: nil)]
        #expect(RawStacking.exposureStops(frames) == [0, -2, 1, 0])
        #expect(RawStacking.mode(for: [0, -2, 1]) == .hdrBracket3)
        #expect(RawStacking.mode(for: [0, 0.1, 0]) == .uniform3)
        #expect(RawStacking.exposureStops([frame("0", 0, exposure: nil), frame("1", 0)]) == [0, 0])
    }

    @Test func aBundleHoldsItsFramesExactly() throws {
        let frames = [Data("first".utf8), Data("second frame".utf8), Data([0, 1, 2])]
        let bundle = try #require(RawStacking.Bundle.encode(frames))
        #expect(RawStacking.Bundle.isBundle(bundle))
        #expect(RawStacking.Bundle.frames(in: bundle) == frames)
        #expect(RawStacking.Bundle.encode([Data("one".utf8)]) == nil)
        #expect(RawStacking.Bundle.encode(Array(repeating: Data("x".utf8), count: 5)) == nil)
        #expect(RawStacking.Bundle.encode([Data(), Data("x".utf8)]) == nil)
        #expect(RawStacking.Bundle.frames(in: bundle.dropLast()) == nil, "a cut file is not a stack")
        #expect(RawStacking.Bundle.frames(in: bundle + Data([9])) == nil)
        #expect(RawStacking.Bundle.frames(in: Data("BOKKISTK".utf8)) == nil)
        #expect(RawStacking.Bundle.frames(in: Data("not a stack at all".utf8)) == nil)
    }

    @Test func wordsForTheButtonAndTheMerge() {
        #expect(RawStacking.buttonTitle(3) == "Stack 3 RAW photos")
        #expect(RawStacking.mergedText(merged: 3, of: 3) == nil)
        #expect(RawStacking.mergedText(merged: 2, of: 3) == "Only 2 of 3 RAW photos could be merged.")
        #expect(RawStacking.mergedText(merged: 1, of: 3)?.contains("could not be merged") == true)
    }

    @Test(.enabled(if: hasRealDNG)) func aRecipeSetsTheDevelopExposure() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: realDNGPath))
        var params = RawDevelopParams.standard
        params.baseEV = 1.5
        let developed = try #require(BayerDeveloper.developed(data, params: params))
        #expect(developed.exposureEV == 1.5)
        let engine = FilterEngine()
        let key = RawRecipes.facts(of: data).captureKey
        try #require(!key.isEmpty)
        engine.recipes.remember(camRecipe(key: key, ev: 1.5, rolloff: 0.5))
        let photo = try #require(await engine.load(data))
        #expect(photo.rawDevelop?.baseEV == 1.5 && photo.rawExposureEV == 1.5)
    }

    @Test(.enabled(if: hasRealDNG)) func aStackOpensAsOneRaw() async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: realDNGPath))
        let bundle = try #require(RawStacking.Bundle.encode([data, data]))
        let photo = try #require(await FilterEngine().load(bundle))
        let stack = try #require(photo.rawStack)
        #expect(stack.frames == 2 && stack.merged >= 1)
        #expect(photo.rawEngine == .bokkiMetalZero)
        #expect(photo.info.data == data, "the reference frame is the photo's file")
    }
}
