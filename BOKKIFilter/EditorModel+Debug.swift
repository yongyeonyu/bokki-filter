import CameraLUTRender
import SwiftUI

extension EditorModel {
    /// Debug builds open a photo when launched with `-BokkiDemoPhoto`, so a device can be checked by command (`debugPhoto`
    /// says which).
    /// `-BokkiDemoLook id`, `-BokkiDemoStrength n` and `-BokkiDemoFacesOff` set what a touch would; `-BokkiDemoEarly` opens
    /// the picture before the looks are ready. The other `-BokkiDemo…` arguments (`-BokkiDemoBatch` too, which writes
    /// `Documents/batch-log.txt`) act only with `-BokkiDemoPhoto` or `-BokkiDemoVideo`.
    func openDebugPhoto() async {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        if arguments.contains("-BokkiDemoCreatorDenied") {
            photosAccessMessage = Self.creatorAccessNote
            return
        }
        if arguments.contains("-BokkiDemoMissingQR"), let sample = Bundle.main.url(forResource: "sample-video", withExtension: "mp4") {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            do {
                try FileManager.default.copyItem(at: sample, to: copy)
                beginImport(fromChart: true, reporting: { ([.file(copy)], .none) })
                await importTask?.value
            } catch { message = "The sample video could not be opened." }
            return
        }
        if arguments.contains("-BokkiDemoSlate"), let sample = Bundle.main.url(forResource: "sample-video", withExtension: "mp4") {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("demo-slate.mp4")
            try? FileManager.default.removeItem(at: copy)
            do {
                try FileManager.default.copyItem(at: sample, to: copy)
                await open(items: [.file(copy)])
            } catch { message = "The sample video could not be opened." }
            return
        }
        if arguments.contains("-BokkiDemoVideo") {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("demo-video.mov")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: documents.appendingPathComponent("bench-4k.mov"), to: copy)
            await open(video: copy)
            if let look = value("-BokkiDemoLook") { selected = look }
            await applyDebugArguments(documents: documents, value: value)
            await FilterBench.notePreviewSpeed(seconds: 8)
            return
        }
        guard arguments.contains("-BokkiDemoPhoto"), let data = Self.debugPhoto(named: value("-BokkiDemoFile"), in: documents) else { return }
        await open(data)
        // A RAW photo: `-BokkiDemoRawBoost x` moves the RAW slider the way a touch would (0...0.35).
        if let text = value("-BokkiDemoRawBoost"), let boost = Float(text) {
            rawBoostDraft = boost
            commitRawBoost()
            await rawTask?.value
        }
        if let look = value("-BokkiDemoLook") { selected = look }
        await applyDebugArguments(documents: documents, value: value)
        #endif
    }

    /// `-BokkiDemoAlbum <folder in Documents>` swaps the library for the files in that folder (a few generated pictures when there is
    /// none, since a UI test cannot put files there); `-BokkiDemoOpenAlbum` then opens its album as if it had been picked.
    func installDebugLibrary() {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-BokkiDemoAlbum"), arguments.indices.contains(at + 1),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        var folder = documents.appendingPathComponent(arguments[at + 1], isDirectory: true)
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { !$0.hasPrefix(".") } ?? []
        if existing.isEmpty { folder = Self.generatedAlbumFolder() }
        libraryReader = FakePhotoLibraryReader(folder: folder)
        #endif
    }

    func openDebugAlbum() async {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-BokkiDemoOpenAlbum"),
              let group = await libraryReader.groups().albums.first else { return }
        openLibraryGroup(group, items: await libraryReader.items(in: group))
        #endif
    }

    #if DEBUG
    /// Five gradient pictures in a temporary folder: the album a UI test opens.
    private static func generatedAlbumFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-album", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pairs: [(UIColor, UIColor)] = [(.systemTeal, .systemOrange), (.systemPink, .systemYellow), (.systemIndigo, .systemMint),
                                           (.systemGreen, .systemBlue), (.systemRed, .systemCyan)]
        for (index, pair) in pairs.enumerated() {
            let data = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).jpegData(withCompressionQuality: 0.9) { context in
                let colors = [pair.0.cgColor, pair.1.cgColor] as CFArray
                guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else { return }
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 600, y: 400), options: [])
            }
            try? data.write(to: folder.appendingPathComponent(String(format: "IMG_%04d.jpg", index + 1)))
        }
        return folder
    }

    /// The file `-BokkiDemoFile` names in Documents; without a name, `demo.jpg` there, else the bundled sample portrait
    /// (a UI test cannot put a file there, and some need a person in the picture). A name that is not there gives a plain
    /// gradient, wider than it is tall, for the tests that want that.
    static func debugPhoto(named name: String?, in documents: URL) -> Data? {
        if let data = try? Data(contentsOf: documents.appendingPathComponent(name ?? "demo.jpg")) { return data }
        if name == nil, let url = sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }),
           let data = try? Data(contentsOf: url) { return data }
        return sampleGradientJPEG()
    }

    private static func sampleGradientJPEG() -> Data? {
        UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400)).jpegData(withCompressionQuality: 0.9) { context in
            let colors = [UIColor.systemTeal.cgColor, UIColor.systemOrange.cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 600, y: 400), options: [])
        }
    }

    private func applyDebugArguments(documents: URL, value: (String) -> String?) async {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-BokkiDemoForgetYours") {
            for look in looks where look.id != CameraLUTRecipe.customIdentifier && CameraLUTRecipe.isUserEditable(look.id) { remove(look) }
            UserLooks.saveRecipe(nil, forIdentifier: CameraLUTRecipe.customIdentifier)
        }
        // Each file brought in as a pick would be; the last one that reads ends up selected.
        for name in value("-BokkiDemoImport")?.split(separator: ",") ?? [] {
            let start = Date()
            await importCube(documents.appendingPathComponent(String(name)))
            let line = "\(name): \(Int(Date().timeIntervalSince(start) * 1000)) ms: \(message ?? "ok")\n"
            let log = documents.appendingPathComponent("import-log.txt")
            try? ((try? String(contentsOf: log, encoding: .utf8)) ?? "").appending(line).write(to: log, atomically: true, encoding: .utf8)
            message = nil
        }
        if arguments.contains("-BokkiDemoCustom") { selected = CameraLUTRecipe.customIdentifier }
        await openDebugDecorations(value: value)
        // A light effect on the open photo (the date stamp), for the purchase screen's "Save Without PRO Effects". Without PRO a
        // new picture lets its light go once it is on screen (`startNewWork`), so the stamp goes on a moment after that, the way
        // a photo looks that had it when the trial ended.
        if arguments.contains("-BokkiDemoStamp") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                light.dateStamp = .default
            }
        }
        if let tune = value("-BokkiDemoTune") {
            var recipe = CameraLUTRecipe.recipe(forIdentifier: selected) ?? CameraLUTRecipe()
            let numbers = tune.split(separator: ",").compactMap { Double($0) }
            if numbers.count == 6 {
                (recipe.baseChroma, recipe.contrast, recipe.warmth, recipe.tint, recipe.shadows, recipe.highlights)
                    = (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4], numbers[5])
                UserLooks.saveRecipe(recipe, forIdentifier: selected)
                recipeRevision += 1
            }
        }
        if arguments.contains("-BokkiDemoShowTuning") { tuning = selectedLook }
        if arguments.contains("-BokkiDemoGroupYours") { group = UserLooks.groupName }
        if arguments.contains("-BokkiDemoSave") { Task { await save(to: .share) } }
        if let list = value("-BokkiDemoBatch"), let look = selectedLook {
            // Copies of files in Documents, standing in for picked items; the result goes to a log.
            var sources: [URL] = []
            for name in list.split(separator: ",") {
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)-\(name)")
                if (try? FileManager.default.copyItem(at: documents.appendingPathComponent(String(name)), to: copy)) != nil { sources.append(copy) }
            }
            let start = Date()
            let result = try? await BatchExport.run(sources, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine) { _ in }
            let text = "seconds \(Date().timeIntervalSince(start)), saved \(result?.saved.map(\.lastPathComponent) ?? []), failed \(result?.failed ?? -1), \(result?.failures ?? [])\n"
            try? text.write(to: documents.appendingPathComponent("batch-log.txt"), atomically: true, encoding: .utf8)
            for file in result?.saved ?? [] { try? FileManager.default.copyItem(at: file, to: documents.appendingPathComponent("batchout-\(file.lastPathComponent)")) }
            if let result { finishBatch(saved: result.saved, failed: result.failed) }
        }
        if let text = value("-BokkiDemoStrength"), let number = Double(text) { strength = number }
        if arguments.contains("-BokkiDemoFacesOff") { usesFaces = false }
    }
    #endif

    #if DEBUG
    /// `-BokkiDemoMarket`: opens the market with made-up looks (no server): for looking at the screen. `-BokkiDemoPoints`: the
    /// same made-up account in the profile button's sheet.
    func openDebugMarket() {
        let showsPointsDemo = ProcessInfo.processInfo.arguments.contains("-BokkiDemoPoints")
        guard ProcessInfo.processInfo.arguments.contains("-BokkiDemoMarket") || showsPointsDemo else { return }
        Self.demoMarket = true
        let makers: [(String, String, String)] = [("Kyoto Film", "U_MO_C", "KR"), ("Paris Rain", "mina.k", "FR"), ("Lisbon Gold", "tomas_p", "PT"),
                                                    ("Seoul Night", "bokki", "KR"), ("Oslo Frost", "ingrid", "NO"), ("Tokyo Pop", "ren", "JP")]
        market.filters = makers.enumerated().map { i, m in
            MarketClient.Filter(id: "demo\(i)", name: m.0, displayName: "\(m.0) \u{00B7} City", city: "City", cityId: i, cityCountry: m.2, official: false,
                                creator: .init(id: "c\(i)", nickname: m.1, country: m.2), baseId: i % 2 == 0 ? "shotguide-kyoto_film" : nil,
                                advanced: false, likes: 120 - i * 17, uses: 300 - i * 40, liked: i == 1, createdAt: 0,
                                photos: .init(after: "demo:\(Double(i) / 6 + 0.05):1", before: "demo:\(Double(i) / 6 + 0.05):0"))
        }
        // Prices as the server gives them: the BOKKI team's look is free, the others cost points.
        for index in market.filters.indices { market.filters[index].price = market.filters[index].creator.nickname == "bokki" ? 0 : 200 }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-BokkiDemoMarketEmpty") { market.filters = [] }
        if arguments.contains("-BokkiDemoMarketAccount") || showsPointsDemo {
            let mine = market.filters.prefix(3).map { f in
                "{\"id\":\"\(f.id)\",\"name\":\"\(f.name)\",\"displayName\":\"\(f.displayName)\",\"city\":\"City\",\"cityId\":1,\"cityCountry\":\"KR\",\"official\":\(f.id == "demo2"),\"creator\":{\"id\":\"me\",\"nickname\":\"U_MO_C\",\"country\":\"KR\"},\"baseId\":null,\"likes\":\(f.likes),\"uses\":\(f.uses),\"createdAt\":0,\"photos\":{\"after\":\"\(f.photos.after)\",\"before\":\"\(f.photos.before)\"}}"
            }.joined(separator: ",")
            // `-BokkiDemoBlocked`: two blocked creators for the list of blocked creators.
            let blocked = arguments.contains("-BokkiDemoBlocked")
                ? "\"blocked\":[\"c4\",\"c5\"],\"blockedCreators\":[{\"id\":\"c4\",\"nickname\":\"ingrid\",\"country\":\"NO\"},{\"id\":\"c5\",\"nickname\":\"ren\",\"country\":\"JP\"}],"
                : ""
            if !blocked.isEmpty {
                // Only the made-up ones: blocks left on this simulator by an earlier run are cleared.
                defaults.removeObject(forKey: Self.blockedKey)
                defaults.removeObject(forKey: Self.blockedNamesKey)
            }
            let json = """
            {\(blocked)"id":"me","nickname":"U_MO_C","nicknameIsDefault":false,"nicknameChangeableAt":4000000000,"country":"KR","acceptedTerms":true,"paid":true,
             "banned":false,"points":{"available":340,"pending":12},"unlocks":[],"filters":[\(mine)],
             "registrations":[{"id":"r1","filterId":"demo0","name":"Daegu Film","country":"KR","status":"pending","note":null,"shippedVersion":null},
                              {"id":"r2","filterId":"demo1","name":"Busan Rain","country":"KR","status":"needs_rename","note":"Could you pick another name?","shippedVersion":null}],
             "history":[{"kind":"like","points":10,"at":1795400000,"availableAt":1795486400},
                        {"kind":"registration","points":-200,"at":1795300000,"availableAt":1795300000,"name":"Daegu Film"},
                        {"kind":"use","points":10,"at":1795200000,"availableAt":1795200000},
                        {"kind":"like","points":10,"at":1795100000,"availableAt":1795100000},
                        {"kind":"unlock","points":-200,"at":1795000000,"availableAt":1795000000,"look":"shotguide-pirate_gold"},
                        {"kind":"refund","points":200,"at":1794900000,"availableAt":1794900000,"name":"Busan Rain"}]}
            """
            market.me = try? JSONDecoder().decode(MarketClient.Me.self, from: Data(json.utf8))
            // The first card is the person's own, for its … menu (Register, Delete).
            if let first = market.filters.first {
                market.filters[0] = MarketClient.Filter(id: first.id, name: first.name, displayName: first.displayName, city: first.city,
                                                        cityId: first.cityId, cityCountry: first.cityCountry, official: false,
                                                        creator: .init(id: "me", nickname: "U_MO_C", country: "KR"), baseId: first.baseId,
                                                        advanced: false, likes: first.likes, uses: first.uses, liked: nil,
                                                        createdAt: 0, photos: first.photos)
            }
            market.showsAccount = !arguments.contains("-BokkiDemoMarketCards")
        }
        if showsPointsDemo {
            market.showsAccount = false
            showsPoints = true
        } else {
            market.shows = true
        }
        // `-BokkiDemoMarketShare`: the share sheet over the market, on the first city look, with the open photo.
        if arguments.contains("-BokkiDemoMarketShare") { market.sharing = looks.first { $0.id.hasPrefix("shotguide-") } }
    }
    #endif
}
