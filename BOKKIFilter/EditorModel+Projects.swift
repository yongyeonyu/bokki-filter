import CameraContracts
import CameraLUTRender
import SwiftUI

extension EditorModel {
    var canSaveProject: Bool { showsEditor && !exporting && !restoringProjectState && importProgress == nil }

    /// "Save project": the open item, or the whole batch, with the look and its settings, in the app's folder. PRO.
    func saveProject(named name: String) {
        // A stopped save is not waited for: it only cleans up after itself.
        guard requirePro(), canSaveProject, projectTask?.isCancelled ?? true else { return }
        let id = UUID().uuidString
        let state = currentProjectState()
        let edits = batchEdits()
        let ids = batch.map(\.id)
        let all = projectSources()
        // A project holds at most `itemLimit` items (reading one keeps no more): only those are copied, and the person is told.
        let sources = Array(all.prefix(ProjectFile.itemLimit))
        let capped = all.count > sources.count
        let position = min(max(batchPosition, 0), max(sources.count - 1, 0))
        // The chosen part belongs to one photo: a batch or a movie keeps none.
        let kept = (batch.count <= 1 && video == nil) ? activeCutout : nil
        let picture = graded
        importProgress = 0
        // The import running now, if any: a newer one owns the progress badge, and this save leaves it alone.
        let importBefore = importTask
        projectTask = Task { [weak self] in
            guard let self else { return }
            defer {
                // A save is stopped by anything that opens (or closes): that has already let go of this task, owns the progress
                // badge from then on, and may have begun a newer save. A save that ran to the end lets go of both itself.
                if !Task.isCancelled {
                    self.projectTask = nil
                    if self.importTask == importBefore { self.importProgress = nil }
                }
            }
            do {
                var items: [ProjectFile.Item] = []
                var keptFlags: [Bool] = []
                var skipped = 0
                var firstError: Error?
                try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
                for (index, source) in sources.enumerated() {
                    guard !Task.isCancelled else { throw CancellationError() }
                    // One item that cannot be read (deleted from the library, an iCloud download that failed) is left out and
                    // counted: the rest of the project is still kept.
                    let found: ProjectFile.Item?
                    do {
                        found = try await self.keepSource(source, index: index, in: id)
                    } catch {
                        guard !Task.isCancelled, !(error is CancellationError) else { throw CancellationError() }
                        skipped += 1
                        if firstError == nil { firstError = error }
                        keptFlags.append(false)
                        continue
                    }
                    if var item = found {
                        if ids.indices.contains(index), let edit = edits.own[ids[index]] {
                            item.edit = try Self.projectEdit(edit, index: items.count, in: id)
                        }
                        items.append(item)
                    }
                    keptFlags.append(found != nil)
                }
                guard !Task.isCancelled else { throw CancellationError() }
                guard !items.isEmpty else { throw firstError ?? CocoaError(.fileReadUnknown) }
                var cutout: ProjectCutout?
                if let kept { cutout = try Self.writeCutout(kept, as: ProjectCutout.maskFile, in: id) }
                guard !Task.isCancelled else { throw CancellationError() }
                let left = all.count - sources.count
                if let picture {
                    let small = await Task.detached(priority: .utility) { Projects.thumbnailData(picture) }.value
                    Projects.writeThumbnail(small, toFolder: Projects.folder(id))
                }
                guard !Task.isCancelled else { throw CancellationError() }
                try Projects.write(ProjectFile(name: Projects.cleanName(name), savedAt: Date(), items: items,
                                               position: Projects.mappedPosition(position, kept: keptFlags) ?? 0,
                                               lookID: state.lookID, strength: state.strength, usesFaces: state.usesFaces,
                                               light: state.light, recipe: state.recipe, cutout: cutout,
                                               rawBoost: state.rawBoost, leftOut: left > 0 ? left : nil, decor: state.decor,
                                               rawRecipes: state.rawRecipes, movie: state.movie, adaptiveSeoul: state.adaptiveSeoul,
                                               sceneVersion: state.sceneVersion), id: id)
                self.projects = Projects.list()
                self.showStatus("Project saved")
                let notes = [skipped > 0 ? Self.skippedText(count: skipped, reason: firstError.map(Self.keepFailureText)) : nil,
                             capped ? Projects.cappedText : nil].compactMap { $0 }
                if !notes.isEmpty { self.message = notes.joined(separator: " ") }
            } catch {
                Projects.delete(id)
                if !(error is CancellationError), !Task.isCancelled {
                    self.message = "The project could not be saved. \(Self.keepFailureText(error))"
                }
            }
        }
    }

    /// Why an item could not be kept, in the person's words.
    static func keepFailureText(_ error: Error) -> String {
        if error is LibraryFetchError { return libraryText(error) }
        return error.localizedDescription
    }

    /// Writes a cut-out's mask into the project and returns the rest of it.
    nonisolated static func writeCutout(_ cutout: Cutout, as file: String, in id: String) throws -> ProjectCutout {
        try writeCutout(cutout, as: file, inFolder: Projects.folder(id))
    }

    /// `writeCutout` into a folder named when the write began.
    nonisolated static func writeCutout(_ cutout: Cutout, as file: String, inFolder folder: URL) throws -> ProjectCutout {
        guard let png = UIImage(cgImage: cutout.mask).pngData() else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: folder.appendingPathComponent(file), options: .atomic)
        return ProjectCutout(feather: cutout.feather, inside: cutout.inside, outside: cutout.outside,
                             insideLookID: cutout.insideLook?.id, outsideLookID: cutout.outsideLook?.id,
                             style: cutout.style.isPlain ? nil : cutout.style)
    }

    /// A batch photo's own edit as the project keeps it, its mask written beside it.
    nonisolated static func projectEdit(_ edit: PhotoEdit, index: Int, in id: String) throws -> ProjectEdit {
        try projectEdit(edit, index: index, inFolder: Projects.folder(id))
    }

    nonisolated static func projectEdit(_ edit: PhotoEdit, index: Int, inFolder folder: URL) throws -> ProjectEdit {
        let mask = Projects.maskFile(index)
        let cutout = try edit.cutout.map { try writeCutout($0, as: mask, inFolder: folder) }
        let choice = edit.choice
        return ProjectEdit(lookID: choice.lookID, strength: choice.strength, usesFaces: choice.usesFaces, light: choice.light,
                           cutout: cutout, mask: cutout == nil ? nil : mask)
    }

    /// The newest recipes, as many as a project keeps; nil when there are none.
    nonisolated static func projectRecipes(_ all: [RawDevelopRecipe]) -> [RawDevelopRecipe]? {
        all.isEmpty ? nil : Array(all.suffix(ProjectFile.recipeLimit))
    }

    struct ProjectState: Sendable {
        var lookID: String
        var strength: Double
        var usesFaces: Bool
        var light: LightEffects
        var recipe: CameraLUTRecipe?
        var rawBoost: Float?
        var decor: Decoration?
        var rawRecipes: [RawDevelopRecipe]? = nil
        var movie: ProjectFile.Movie? = nil
        var adaptiveSeoul: Bool? = nil
        var sceneVersion: Int? = nil
    }

    func currentProjectState() -> ProjectState {
        // A batch keeps what its items share; a photo with its own choice carries that on its item.
        let choice = batch.isEmpty ? currentChoice : batchEdits().common
        let look = looks.first { $0.id == choice.lookID }
        return ProjectState(lookID: choice.lookID, strength: choice.strength, usesFaces: choice.usesFaces, light: choice.light,
                     recipe: look.flatMap { isColorEditable($0) ? CameraLUTRecipe.recipe(forIdentifier: $0.id) : nil },
                     rawBoost: photo?.rawDevelop?.boostAmount,
                     decor: canDecorate && !decorDesk.decoration.isEmpty ? decorDesk.decoration : nil,
                     rawRecipes: Self.projectRecipes(engine.recipes.all),
                     movie: video != nil && batch.count <= 1
                        ? .init(slate: lookSlate?.payload, convertsLog: convertsLog || (slateCamera != nil && slateInput == nil),
                                trim: movieTrim) : nil, adaptiveSeoul: sceneEdition.includes(FilterLook.seoulID) ? true : nil,
                     sceneVersion: sceneEdition == .fiveCities ? sceneEdition.rawValue : nil)
    }

    /// What is open, as things to keep: the batch's items, or the one open item.
    enum ProjectSource {
        case imported(ImportedItem)
        case openPhoto(Data)
        case openMovie(URL)
    }

    func projectSources() -> [ProjectSource] {
        if !batch.isEmpty { return batch.map(ProjectSource.imported) }
        if let creatorSource { return [.imported(.asset(creatorSource))] }
        if let video { return [.openMovie(video)] }
        if let data = photo?.info.data { return [.openPhoto(data)] }
        return []
    }

    /// Keeps one source: a photo or a Files movie is copied in; a library movie is only named.
    func keepSource(_ source: ProjectSource, index: Int, in id: String) async throws -> ProjectFile.Item? {
        func destination(_ ext: String) -> (name: String, url: URL) {
            let name = "item-\(index).\(ext.isEmpty ? "dat" : ext)"
            let url = Projects.folder(id).appendingPathComponent(name)
            // The automatic project's folder is used again: a copy left from an earlier write would make the copy throw.
            try? FileManager.default.removeItem(at: url)
            return (name, url)
        }
        switch source {
        case .openPhoto(let data):
            let target = destination("img")
            try data.write(to: target.url, options: .atomic)
            return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: false)
        case .openMovie(let url):
            let target = destination(url.pathExtension.isEmpty ? "mov" : url.pathExtension)
            try FileManager.default.copyItem(at: url, to: target.url)
            return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: true)
        case .imported(let item):
            switch item {
            case .file(let url):
                let target = destination(url.pathExtension)
                try FileManager.default.copyItem(at: url, to: target.url)
                return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: item.isMovie)
            case .asset(let library):
                if library.isMovie || library.creatorReference {
                    return ProjectFile.Item(kind: .library, file: nil, libraryID: library.id, isMovie: library.isMovie,
                                            creatorReference: library.creatorReference ? true : nil)
                }
                let target = destination("img")
                if let kept = keptAsset, kept.id == library.id, FileManager.default.fileExists(atPath: kept.url.path) {
                    try FileManager.default.copyItem(at: kept.url, to: target.url)
                } else {
                    switch await fetchOpened(library) {
                    case .success(let fetched):
                        defer { discardAsset(fetched) }
                        try FileManager.default.copyItem(at: fetched, to: target.url)
                    case .failure(let error): throw error
                    }
                }
                return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: false)
            case .picker(let picked):
                if item.isMovie {
                    if let identifier = picked.itemIdentifier { return ProjectFile.Item(kind: .library, file: nil, libraryID: identifier, isMovie: true) }
                    guard let file = await loadVideoFile(picked) else { throw CocoaError(.fileReadUnknown) }
                    let target = destination(file.url.pathExtension)
                    try FileManager.default.copyItem(at: file.url, to: target.url)
                    return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: true)
                }
                guard let data = try? await picked.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadUnknown) }
                let target = destination("img")
                try data.write(to: target.url, options: .atomic)
                return ProjectFile.Item(kind: .file, file: target.name, libraryID: nil, isMovie: false)
            }
        }
    }

    // MARK: Opening

    /// Opens a saved project as if its items had been picked, then puts back the look and settings it was left with.
    func openProject(_ id: String) {
        // Right after launch the App Store may not have answered yet: wait for it rather than ask a buyer to buy.
        if store.access == .unknown {
            Task { [weak self] in
                await self?.store.refreshEntitlements()
                if let self, store.access != .unknown { openProject(id) }
            }
            return
        }
        guard requirePro() else { return }
        guard !exporting, let checked = Projects.readChecked(id) else {
            message = "This project could not be opened."
            return
        }
        let file = checked.file, dropped = checked.dropped
        // Learnt before any item opens, so the project's RAWs come back developed as they were.
        file.rawRecipes?.forEach(engine.recipes.remember)
        // A project save still copying is stopped: what it copies from is about to be replaced.
        if let saving = projectTask {
            saving.cancel()
            projectTask = nil
        }
        // Built here, on the main actor as before, so that what is missing is counted and the open item is known by its id.
        let (items, kept) = Self.projectItems(file, id: id)
        let openID = Projects.mappedPosition(file.position, kept: kept).map { items[$0].id }
        // The photos' own edits are read now, while the project's folder is certainly there, and known by the new items' ids.
        var unreadable = false
        var removed = false
        var edits: [String: PhotoEdit] = [:]
        for (item, saved) in zip(items, zip(file.items, kept).filter(\.1).map(\.0)) {
            guard let edit = saved.edit else { continue }
            var separated: Cutout?
            if let part = edit.cutout {
                if let name = edit.mask, let mask = Projects.maskImage(in: id, file: name) {
                    separated = cutout(from: part, mask: mask, lookID: edit.lookID)
                    if lacksLook(part) { removed = true }
                } else {
                    unreadable = true
                }
            }
            // A look deleted since the project was saved is not put on anything: the photo is left plain, and the person told.
            let exists = hasLook(edit.lookID)
            if !exists { removed = true }
            let lookID = exists ? edit.lookID : plainLook.id
            edits[item.id] = PhotoEdit(choice: LookChoice(lookID: lookID, strength: edit.strength,
                                                          usesFaces: edit.usesFaces, light: edit.light), cutout: separated)
        }
        let missing = dropped + kept.filter { !$0 }.count
        // Read before the import begins: an automatic project still being written may delete this one's folder.
        let partMask = file.cutout == nil ? nil : Projects.maskImage(in: id)
        let generation = importGeneration, openedBefore = opened, messageBefore = message
        // A project's choices take precedence over any capture recipe or QR in its source.
        let camera = file.movie?.card.flatMap { $0.isLog ? $0.camera : nil }
        let loading = Task.detached(priority: .userInitiated) {
            camera.flatMap { UserLooks.input(for: $0) }
        }
        // Keep import busy until the conversion is ready. A late LUT must not overwrite a newer edit.
        beginImport(restoringProject: true, projectScenes: file.sceneEdition, reporting: {
            _ = await loading.value
            return (items, Skipped.none)
        })
        guard let task = importTask else { return }
        Task { [weak self] in
            let input = await loading.value
            await task.value
            guard let self, !Task.isCancelled else { return }
            // Only this project's import, and only when it opened something: a newer pick, a close or a failed import
            // leaves the looks, the custom recipe and the picture of whatever is open alone.
            guard self.importTask == task else { return }
            defer { if self.importTask == task { self.restoringProjectState = false } }
            let mine = self.importGeneration == generation + 1 && self.opened != openedBefore && self.showsEditor
            // What the import said (items it could not read) is kept, with what putting the state back says, in one message.
            let importSaid = self.message != messageBefore ? self.message : nil
            var notes: [String] = []
            if mine {
                await self.applyProjectState(file, id: id, openID: openID, edits: edits, partMask: partMask, removedLook: removed, input: input)
                guard self.importTask == task else { return }
                // A temporary project opened again goes on in its own folder, under its own name, rather than a new one each time.
                if file.auto == true, missing == 0, self.autosaveSources.count == file.items.count {
                    var session = AutosaveSession(id: id, sources: self.autosaveSources)
                    session.stored = Dictionary(uniqueKeysWithValues: file.items.enumerated().map { entry in
                        var item = entry.element
                        item.edit = nil  // written again from the edits as they are now
                        return (entry.offset, item)
                    })
                    session.name = file.name
                    self.autosave = session
                }
                if self.message != importSaid, let said = self.message { notes.append(said) }
                if unreadable { notes.append(Self.unreadablePartText) }
                if file.leftOut != nil { notes.append(Projects.cappedText) }
            }
            let missingText = (mine || items.isEmpty) ? Projects.missingText(missing) : nil
            if missingText != nil || !notes.isEmpty {
                self.message = ([missingText, importSaid].compactMap { $0 } + notes).joined(separator: " ")
            }
        }
    }

    /// The project's items as things to import: a copied file is copied again (the batch deletes what it holds, and the project
    /// stays whole); `kept` says which of `file.items` could be brought in, in the same order.
    private static func projectItems(_ file: ProjectFile, id: String) -> (items: [ImportedItem], kept: [Bool]) {
        var items: [ImportedItem] = []
        var kept: [Bool] = []
        for item in file.items {
            var found: ImportedItem?
            switch item.kind {
            case .file:
                if let source = Projects.url(of: item, in: id) {
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                        .appendingPathExtension(source.pathExtension)
                    if (try? FileManager.default.copyItem(at: source, to: copy)) != nil { found = .file(copy) }
                }
            case .library:
                if let identifier = item.libraryID {
                    found = .asset(LibraryItem(id: identifier, isMovie: item.isMovie, duration: 0, pixelWidth: 0, pixelHeight: 0, originalFilename: "", creatorReference: item.creatorReference == true))
                }
            }
            if let found { items.append(found) }
            kept.append(found != nil)
        }
        return (items, kept)
    }

    /// `openID`: the batch item the project was left on (`ImportedItem.id`); when it could not be read it is the first one
    /// that opened. Without it, `file.position` is used as it is.
    /// `removedLook`: a photo's own look, or one of its layers', was deleted since the project was saved (found by the caller).
    func applyProjectState(_ file: ProjectFile, id: String? = nil, openID: String? = nil, edits: [String: PhotoEdit] = [:],
                           partMask: CGImage? = nil, removedLook: Bool = false, input: DLogConversion? = nil) async {
        applyingProject = true
        configureScenes(file.sceneEdition)
        defer {
            applyingProject = false
            rebaseEditHistoryPreservingClean()
        }
        var notes: [String] = []
        if let movie = file.movie, file.items.count == 1, video != nil, batch.count <= 1 {
            movieTrim = movie.trim.flatMap { MovieTrim.clamped(start: $0.start, end: $0.end, duration: movieDesk.duration) }
            if detectedLog == nil {
                if let card = movie.card {
                    strengthBeforeCapture = strength
                    lookSlate = card
                    slateInput = card.isLog ? input : nil
                    convertsLog = movie.convertsLog && slateInput != nil
                    if card.isLog && slateInput == nil {
                        group = nil
                        notes.append(missingInputText(card.camera))
                    }
                } else {
                    convertsLog = movie.convertsLog
                }
            }
        }
        var removed = removedLook
        if let recipe = file.recipe, CameraLUTRecipe.isUserEditable(file.lookID) {
            UserLooks.saveRecipe(recipe, forIdentifier: file.lookID)
            recipeRevision += 1
        }
        // A look deleted since: the picture is left plain rather than with whatever look was open before.
        if hasLook(file.lookID) {
            // A photo-only look does not suit a movie (the project's photo may be gone and a movie opened instead).
            let photoOnly = looks.first { $0.id == file.lookID }?.isPhotoOnly ?? CameraLUTPresets.isPhotoOnly(file.lookID)
            selected = video != nil && photoOnly ? plainLook.id : file.lookID
        } else {
            selected = plainLook.id
            removed = true
        }
        strength = file.strength
        usesFaces = file.usesFaces
        light = file.light
        if let boost = file.rawBoost, batch.count <= 1, video == nil {
            rawBoostDraft = boost
            commitRawBoost(recordsHistory: false)
        }
        photoEdits = edits
        // The first item is open already: it takes its own edit before any move, or the move would drop it.
        if let current = openItemID {
            enterItem(current, common: currentChoice)
        } else if file.items.count > 1, let openID, edits[openID] != nil {
            // Only one item of a batch could be brought back: it keeps its own edit all the same.
            enterItem(openID, common: currentChoice)
        }
        let position = openID.map { target in batch.firstIndex { $0.id == target } ?? 0 } ?? file.position
        if position != batchPosition, batch.indices.contains(position) { stepItem(position - batchPosition) }
        // Words, stickers, a drawing and a frame come back on a single photo.
        if let decor = file.decor, canDecorate { decorDesk.reset(); decorDesk.decoration = decor.sanitized }
        // The chosen part comes back with its looks (a photo only).
        if let saved = file.cutout, batch.count <= 1, video == nil {
            if let partMask = partMask ?? id.flatMap({ Projects.maskImage(in: $0) }) {
                restoreCutout(saved, mask: partMask)
                if lacksLook(saved) { removed = true }
            } else {
                notes.append("The chosen part of this project could not be read, so the look is on the whole picture.")
            }
        }
        if removed { notes.insert(Self.removedLookText, at: 0) }
        if !notes.isEmpty { message = notes.joined(separator: " ") }
    }

    nonisolated static let removedLookText = "A look in this project was removed."
    nonisolated static let unreadablePartText = "The chosen part of a photo in this project could not be read."

    /// A look this app has now (plain always is).
    func hasLook(_ id: String) -> Bool { id == plainLook.id || looks.contains { $0.id == id } }

    /// A saved cut-out names a layer look that is no longer there (`cutout(from:)` puts plain on that layer).
    func lacksLook(_ saved: ProjectCutout) -> Bool {
        [saved.insideLookID, saved.outsideLookID].contains { $0.map { !hasLook($0) } ?? false }
    }
}

extension EditorModel {
    func deleteProject(_ id: String) {
        // The automatic project still being written stops with it.
        if autosave?.id == id {
            autosaveTask?.cancel()
            autosaveTask = nil
            autosave = nil
        }
        Projects.delete(id)
        projects = Projects.list()
    }
}
