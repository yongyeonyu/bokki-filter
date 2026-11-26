import CameraLUTRender
import SwiftUI

extension EditorModel {
    var canSaveProject: Bool { showsEditor && !exporting && importProgress == nil }

    /// "Save project": the open item, or the whole batch, with the look and its settings, in the app's folder. PRO.
    func saveProject(named name: String) {
        // A stopped save is not waited for: it only cleans up after itself.
        guard requirePro(), canSaveProject, projectTask?.isCancelled ?? true else { return }
        let id = UUID().uuidString
        let state = currentProjectState()
        let all = projectSources()
        // A project holds at most `itemLimit` items (reading one keeps no more): only those are copied, and the person is told.
        let sources = Array(all.prefix(ProjectFile.itemLimit))
        let capped = all.count > sources.count
        let position = min(max(batchPosition, 0), max(sources.count - 1, 0))
        // The chosen part belongs to one photo: a batch or a movie keeps none.
        let kept = (batch.count <= 1 && video == nil) ? activeCutout : nil
        importProgress = 0
        projectTask = Task { [weak self] in
            guard let self else { return }
            defer {
                // A save is stopped only by something that opens (or closes): that has already let go of this task and owns
                // the progress badge from then on, and a newer save may be under way.
                if !Task.isCancelled {
                    self.projectTask = nil
                    self.importProgress = nil
                }
            }
            do {
                var items: [ProjectFile.Item] = []
                try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
                for (index, source) in sources.enumerated() {
                    guard !Task.isCancelled else { throw CancellationError() }
                    if let item = try await self.store(source, index: index, in: id) { items.append(item) }
                }
                guard !Task.isCancelled else { throw CancellationError() }
                guard !items.isEmpty else { throw CocoaError(.fileReadUnknown) }
                var cutout: ProjectCutout?
                if let kept, let png = UIImage(cgImage: kept.mask).pngData() {
                    try png.write(to: Projects.folder(id).appendingPathComponent(ProjectCutout.maskFile), options: .atomic)
                    cutout = ProjectCutout(feather: kept.feather, inside: kept.inside, outside: kept.outside,
                                           insideLookID: kept.insideLook?.id, outsideLookID: kept.outsideLook?.id,
                                           style: kept.style.isPlain ? nil : kept.style)
                }
                guard !Task.isCancelled else { throw CancellationError() }
                try Projects.write(ProjectFile(name: Projects.cleanName(name), savedAt: Date(), items: items, position: min(position, items.count - 1),
                                               lookID: state.lookID, strength: state.strength, usesFaces: state.usesFaces,
                                               light: state.light, recipe: state.recipe, cutout: cutout,
                                               rawBoost: state.rawBoost), id: id)
                self.projects = Projects.list()
                self.showStatus("Project saved")
                if capped { self.message = Projects.cappedText }
            } catch {
                Projects.delete(id)
                if !(error is CancellationError) { self.message = "The project could not be saved. \(error.localizedDescription)" }
            }
        }
    }

    private struct ProjectState { var lookID: String; var strength: Double; var usesFaces: Bool; var light: LightEffects; var recipe: CameraLUTRecipe?; var rawBoost: Float? }

    private func currentProjectState() -> ProjectState {
        ProjectState(lookID: selected, strength: strength, usesFaces: usesFaces, light: light,
                     recipe: selectedLook.flatMap { isColorEditable($0) ? CameraLUTRecipe.recipe(forIdentifier: $0.id) : nil },
                     rawBoost: photo?.rawDevelop?.boostAmount)
    }

    /// What is open, as things to keep: the batch's items, or the one open item.
    enum ProjectSource {
        case imported(ImportedItem)
        case openPhoto(Data)
        case openMovie(URL)
    }

    private func projectSources() -> [ProjectSource] {
        if !batch.isEmpty { return batch.map(ProjectSource.imported) }
        if let video { return [.openMovie(video)] }
        if let data = photo?.info.data { return [.openPhoto(data)] }
        return []
    }

    /// Keeps one source: a photo or a Files movie is copied in; a library movie is only named.
    private func store(_ source: ProjectSource, index: Int, in id: String) async throws -> ProjectFile.Item? {
        func destination(_ ext: String) -> (name: String, url: URL) {
            let name = "item-\(index).\(ext.isEmpty ? "dat" : ext)"
            return (name, Projects.folder(id).appendingPathComponent(name))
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
                if library.isMovie { return ProjectFile.Item(kind: .library, file: nil, libraryID: library.id, isMovie: true) }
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
        guard !exporting, let checked = Projects.readChecked(id) else {
            message = "This project could not be opened."
            return
        }
        let file = checked.file, dropped = checked.dropped
        // A project save still copying is stopped: what it copies from is about to be replaced.
        if let saving = projectTask {
            saving.cancel()
            projectTask = nil
        }
        // Built here, on the main actor as before, so that what is missing is counted and the open item is known by its id.
        let (items, kept) = Self.projectItems(file, id: id)
        let openID = Projects.mappedPosition(file.position, kept: kept).map { items[$0].id }
        let missing = dropped + kept.filter { !$0 }.count
        let generation = importGeneration, openedBefore = opened, messageBefore = message
        beginImport { items }
        guard let task = importTask else { return }
        Task { [weak self] in
            await task.value
            guard let self, !Task.isCancelled else { return }
            // Only this project's import, and only when it opened something: a newer pick, a close or a failed import
            // leaves the looks, the custom recipe and the picture of whatever is open alone.
            guard self.importTask == task else { return }
            let mine = self.importGeneration == generation + 1 && self.opened != openedBefore && self.showsEditor
            if mine { await self.applyProjectState(file, id: id, openID: openID) }
            if let missingText = Projects.missingText(missing), mine || items.isEmpty {
                let other = self.message != messageBefore ? self.message : nil
                self.message = [missingText, other].compactMap { $0 }.joined(separator: " ")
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
                    found = .asset(LibraryItem(id: identifier, isMovie: item.isMovie, duration: 0, pixelWidth: 0, pixelHeight: 0, originalFilename: ""))
                }
            }
            if let found { items.append(found) }
            kept.append(found != nil)
        }
        return (items, kept)
    }

    /// `openID`: the batch item the project was left on (`ImportedItem.id`); when it could not be read it is the first one
    /// that opened. Without it, `file.position` is used as it is.
    func applyProjectState(_ file: ProjectFile, id: String? = nil, openID: String? = nil) async {
        if let recipe = file.recipe, CameraLUTRecipe.isUserEditable(file.lookID) {
            UserLooks.saveRecipe(recipe, forIdentifier: file.lookID)
            recipeRevision += 1
        }
        if looks.contains(where: { $0.id == file.lookID }) || file.lookID == plainLook.id { selected = file.lookID }
        strength = file.strength
        usesFaces = file.usesFaces
        light = file.light
        if let boost = file.rawBoost, batch.count <= 1, video == nil {
            rawBoostDraft = boost
            commitRawBoost()
        }
        let position = openID.map { target in batch.firstIndex { $0.id == target } ?? 0 } ?? file.position
        if position != batchPosition, batch.indices.contains(position) { stepItem(position - batchPosition) }
        // The chosen part comes back with its looks (a photo only).
        if let saved = file.cutout, let id, batch.count <= 1, video == nil {
            if let mask = Projects.maskImage(in: id) {
                restoreCutout(saved, mask: mask)
            } else {
                message = "The chosen part of this project could not be read, so the look is on the whole picture."
            }
        }
    }
}

extension EditorModel {
    func deleteProject(_ id: String) {
        Projects.delete(id)
        projects = Projects.list()
    }
}
