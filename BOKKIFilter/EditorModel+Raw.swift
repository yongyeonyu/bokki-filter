import CameraContracts
import Foundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension EditorModel {
    /// The RAW slider was let go: the open DNG / RAW is developed again with the new boost, and the look is drawn on it. Only the
    /// picture changes; the look, strength, faces and light stay. Nothing happens for a photo that is not RAW.
    func commitRawBoost(recordsHistory: Bool = true) {
        rawTask?.cancel()
        guard let current = photo, var params = current.rawDevelop else { return }
        params.boostAmount = rawBoostDraft
        guard params.clamped != current.rawDevelop else { return }
        let engine = engine
        rawTask = Task { [weak self] in
            let again = await engine.redeveloped(current, params: params)
            guard let self, !Task.isCancelled, self.photo?.source === current.source else { return }
            let plain = await engine.preview(again, look: plainLook)
            guard !Task.isCancelled, self.photo?.source === current.source else { return }
            self.photo = again
            self.original = plain
            self.thumbnails = [:]
            self.rawRevision += 1
            if recordsHistory {
                self.recordEditStep()
            } else {
                self.rebaseEditHistoryPreservingClean()
            }
            await self.makeThumbnails(again)
        }
    }

    /// Restore only a known, unrendered single capture. Leave saved favourites alone.
    func acceptCapture(_ source: CaptureLook?) {
        guard let source else { return }
        captureLook = source
        guard source.state == .original, source.amount > 0, selected == plainLook.id else { return }
        guard let city = looks.first(where: { $0.id == source.id && $0.cube != nil }),
              video == nil || !city.isPhotoOnly else {
            message = "This BOKKI CAM look is unavailable here. The original is open."
            return
        }
        arriveFromHandover()
        configureScenes(.legacy) // CAM v1 has no scene adaptation flag.
        strengthBeforeCapture = strength
        usesFaces = true
        strength = source.amount * 10
        group = city.group
        selected = city.id
    }

    var captureStatus: String? {
        var parts = [String]()
        if camDevelopedRaw { parts.append("CAM RAW") }
        if let source = captureLook {
            if parts.isEmpty { parts.append("CAM") }
            let name = looks.first { $0.id == source.id }?.name ?? "Unavailable look"
            let level = Int((source.amount * 100).rounded())
            switch source.state {
            case .regions: parts.append("Regional looks")
            case .background: parts.append("Background · \(name) \(level)%")
            case .selection: parts.append("Shot setting · \(name) \(level)%")
            case .rendered:
                parts.append("\(name) \(level)% baked in")
                if selected == source.id && source.amount > 0 && strength > 0 { parts.insert("Same look twice", at: 0) }
            case .original: parts.append("Source · \(name) \(level)%")
            }
        }
        if let reference = activeReference, reference.source == .metadata {
            parts.append(reference.reference.appliedToPixels ? "Chart baked in" : (usesColorReference ? "Chart on" : "Chart off"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Recipes (RAWRECIPE)

    /// A developed result's recipe goes into the engine's book; a refused one is said only when it matters (an import with RAW).
    func learnRawRecipe(from data: Data) -> CaptureLook? {
        guard case .success(let recipe) = RawRecipes.facts(of: data).recipe else { return nil }
        engine.recipes.remember(recipe)
        return CaptureLook.raw(recipe, rendered: true)
    }

    /// Whether an item may be a RAW original, from what is known without reading it.
    nonisolated static func mayBeRaw(_ item: ImportedItem) -> Bool {
        switch item {
        case .file(let url): return isRawType(UTType(filenameExtension: url.pathExtension))
        case .picker(let picked): return picked.supportedContentTypes.contains { isRawType($0) }
        case .asset(let library): return !library.isMovie && isRawType(UTType(filenameExtension: (library.originalFilename as NSString).pathExtension))
        }
    }

    nonisolated static func isRawType(_ type: UTType?) -> Bool {
        guard let type else { return false }
        return type.identifier == "com.adobe.raw-image" || type.conforms(to: .rawImage)
    }

    /// Picks larger than this are not read ahead for the handover (each picked photo would be read twice).
    nonisolated static let handoverPickLimit = 20

    /// Before an import opens anything: the recipes its developed results carry are learnt, and a result whose RAW is in the
    /// same import is left out (대표 2026-12-02), so one exposure is not developed and saved twice. Only an import with a RAW
    /// in it is read ahead, and of a pick only up to `handoverPickLimit` items; library items are not fetched for it.
    func prepareRawHandover(_ items: [ImportedItem]) async -> (items: [ImportedItem], note: String?) {
        guard items.count > 1, items.contains(where: Self.mayBeRaw) else { return (items, nil) }
        let picks = items.filter { if case .picker = $0 { true } else { false } }.count
        var entries: [RawRecipes.ImportEntry] = []
        var refused: RawRecipes.Rejection?
        for item in items {
            guard !Task.isCancelled else { return (items, nil) }
            let facts: RawRecipes.Facts?
            switch item {
            case .file(let url): facts = await Task.detached(priority: .userInitiated) { RawRecipes.facts(at: url) }.value
            case .picker(let picked) where picks <= Self.handoverPickLimit:
                let data = try? await picked.loadTransferable(type: Data.self)
                facts = data.map { data in RawRecipes.facts(of: data) }
            default: facts = nil
            }
            guard let facts else { continue }
            if case .failure(let why) = facts.recipe, refused == nil { refused = why }
            entries.append(.init(id: item.id, kind: facts.kind, captureKey: facts.captureKey, recipe: try? facts.recipe?.get()))
        }
        let plan = RawRecipes.plan(entries)
        engine.recipes.invalidate(plan.ambiguous)
        plan.recipes.forEach(engine.recipes.remember)
        items.filter { plan.leftOut.contains($0.id) }.forEach(removeCopy)
        let conflict = plan.ambiguous.isEmpty ? nil : "Ambiguous RAW matches: \(plan.ambiguous.count). All copies for those shots were kept."
        let notes = [plan.leftOut.isEmpty ? nil : RawRecipes.leftOutText(plan.leftOut.count), conflict, refused?.text].compactMap { $0 }
        return (items.filter { !plan.leftOut.contains($0.id) }, notes.isEmpty ? nil : notes.joined(separator: " "))
    }

    /// Side files (`IMG_0001.bokki.json`) picked in Files with their RAWs: read and learnt, not opened as photos. A side file
    /// whose recipe has no capture key pairs with the RAW of the same name in the same pick. Returns the other files and, when a
    /// side file was refused, why.
    nonisolated static func takeRecipeSidecars(_ urls: [URL], into book: RawRecipeBook) -> (rest: [URL], note: String?) {
        let sidecars = urls.filter { $0.lastPathComponent.lowercased().hasSuffix(RawDevelopHandover.sidecarSuffix) }
        guard !sidecars.isEmpty else { return (urls, nil) }
        let rest = urls.filter { !sidecars.contains($0) }
        var refused: RawRecipes.Rejection?
        for url in sidecars {
            let scoped = url.startAccessingSecurityScopedResource()
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let data = size <= RawRecipes.maximumBytes ? try? Data(contentsOf: url) : nil
            if scoped { url.stopAccessingSecurityScopedResource() }
            guard let data else { refused = refused ?? .tooLarge; continue }
            switch RawRecipes.validated(data) {
            case .failure(let why): refused = refused ?? why
            case .success(var recipe):
                if recipe.captureKey.isEmpty, let raw = rest.first(where: { sidecarStem($0) == sidecarStem(url) }) {
                    let scopedRaw = raw.startAccessingSecurityScopedResource()
                    recipe.captureKey = RawRecipes.facts(at: raw).captureKey
                    if scopedRaw { raw.stopAccessingSecurityScopedResource() }
                }
                book.remember(recipe)
            }
        }
        return (rest, refused?.text)
    }

    /// "IMG_0001" for "IMG_0001.dng" and for "IMG_0001.bokki.json".
    nonisolated static func sidecarStem(_ url: URL) -> String {
        let name = url.lastPathComponent
        if name.lowercased().hasSuffix(RawDevelopHandover.sidecarSuffix) {
            return String(name.dropLast(RawDevelopHandover.sidecarSuffix.count)).lowercased()
        }
        return (name as NSString).deletingPathExtension.lowercased()
    }

    // MARK: Stacking (RAWSTACK)

    /// Batch items further from the open one than this are not looked at for a stack.
    nonisolated static let stackReach = 4

    /// Looks at the batch's RAWs near the open one for frames of the same burst (`RawStacking.selection`) and offers "Stack"
    /// when there are any. Only for a RAW the own engine developed (a Bayer DNG) that is not a stack itself.
    func scanRawStack() {
        stackScanTask?.cancel()
        stackScanTask = nil
        rawStackOffer = nil
        rawStackPlan = []
        guard let photo, photo.rawEngine == .bokkiMetalZero, photo.rawStack == nil, batch.count > 1 else { return }
        let referenceFacts = RawRecipes.facts(of: photo.info.data)
        let reference = RawStacking.Frame(id: "open", facts: referenceFacts)
        // The open item is known by its position only once it has arrived; until then the position may be the one before, so a
        // little more is looked at, and the open file itself (the same exposure) is never taken as another frame.
        let near = batch.indices.filter { abs($0 - batchPosition) <= Self.stackReach }.map { batch[$0] }.filter(Self.mayBeRaw)
        guard !near.isEmpty else { return }
        let source = photo.source
        stackScanTask = Task { [weak self] in
            var frames: [RawStacking.Frame] = []
            for item in near {
                guard let self, !Task.isCancelled else { return }
                if let known = self.rawFrameFacts[item.id] {
                    frames.append(known)
                    continue
                }
                guard let facts = await self.frameFacts(item) else { continue }
                let frame = RawStacking.Frame(id: item.id, facts: facts)
                self.rawFrameFacts[item.id] = frame
                frames.append(frame)
            }
            guard let self, !Task.isCancelled, self.photo?.source === source else { return }
            let others = frames.filter { !($0.captured == reference.captured && $0.exposure == reference.exposure) }
            let chosen = RawStacking.selection(reference: reference, others: others)
            self.rawStackPlan = chosen.dropFirst().map(\.id)
            self.rawStackOffer = chosen.isEmpty ? nil : chosen.count
        }
    }

    /// What a batch item says about itself: from its header when it is a file, else from its data.
    private func frameFacts(_ item: ImportedItem) async -> RawRecipes.Facts? {
        if case .file(let url) = item {
            return await Task.detached(priority: .utility) { RawRecipes.facts(at: url) }.value
        }
        guard let data = await frameData(item) else { return nil }
        return RawRecipes.facts(of: data)
    }

    /// A batch item's bytes: a file read, a pick loaded, a library item fetched (and its fetched file let go again unless it is
    /// the one the batch keeps).
    private func frameData(_ item: ImportedItem) async -> Data? {
        switch item {
        case .file(let url):
            return await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
        case .picker(let picked):
            return try? await picked.loadTransferable(type: Data.self)
        case .asset(let library):
            if let kept = keptAsset, kept.id == library.id {
                return await Task.detached(priority: .userInitiated) { try? Data(contentsOf: kept.url) }.value
            }
            guard case .success(let url) = await fetchOpened(library) else { return nil }
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
            discardAsset(url)
            return data
        }
    }

    /// "Stack": the open RAW and the frames found for it become one more batch item, put first and opened. The frames
    /// themselves stay in the batch as they were. The merge happens when the item opens (and again when it is saved).
    func stackRawBurst() {
        guard let photo, !isStacking, !exporting, rawStackOffer != nil, !rawStackPlan.isEmpty else { return }
        let reference = photo.info.data
        let plan = rawStackPlan
        isStacking = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isStacking = false }
            var frames = [reference]
            for id in plan {
                guard let item = self.batch.first(where: { $0.id == id }), let data = await self.frameData(item) else { continue }
                frames.append(data)
            }
            guard self.photo?.source === photo.source, !self.exporting else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                .appendingPathExtension(RawStacking.Bundle.fileExtension)
            let written = await Task.detached(priority: .userInitiated) { () -> Bool in
                guard let bundle = RawStacking.Bundle.encode(frames) else { return false }
                return (try? bundle.write(to: url, options: .atomic)) != nil
            }.value
            guard written, self.photo?.source === photo.source, !self.exporting else {
                try? FileManager.default.removeItem(at: url)
                if !written { self.message = "These RAW photos could not be stacked." }
                return
            }
            self.rawStackOffer = nil
            self.batch.insert(.file(url), at: 0)
            self.batchPosition += 1
            self.stepItem(-self.batchPosition)
        }
    }
}
