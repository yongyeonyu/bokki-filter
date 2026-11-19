import CameraLUTRender
import SwiftUI

extension EditorModel {
    var canSaveProject: Bool { showsEditor && !exporting && importProgress == nil }

    /// "Save project": the open item, or the whole batch, with the look and its settings, in the app's folder. PRO.
    func saveProject(named name: String) {
        guard requirePro(), canSaveProject, projectTask == nil else { return }
        let id = UUID().uuidString
        let state = currentProjectState()
        let sources = projectSources()
        // The chosen part belongs to one photo: a batch or a movie keeps none.
        let kept = (batch.count <= 1 && video == nil) ? activeCutout : nil
        importProgress = 0
        projectTask = Task { [weak self] in
            guard let self else { return }
            defer { self.projectTask = nil; self.importProgress = nil }
            do {
                var items: [ProjectFile.Item] = []
                try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
                for (index, source) in sources.enumerated() {
                    guard !Task.isCancelled else { throw CancellationError() }
                    if let item = try await self.store(source, index: index, in: id) { items.append(item) }
                }
                guard !items.isEmpty else { throw CocoaError(.fileReadUnknown) }
                var cutout: ProjectCutout?
                if let kept, let png = UIImage(cgImage: kept.mask).pngData() {
                    try png.write(to: Projects.folder(id).appendingPathComponent(ProjectCutout.maskFile), options: .atomic)
                    cutout = ProjectCutout(feather: kept.feather, inside: kept.inside, outside: kept.outside,
                                           insideLookID: kept.insideLook?.id, outsideLookID: kept.outsideLook?.id)
                }
                try Projects.write(ProjectFile(name: Projects.cleanName(name), savedAt: Date(), items: items, position: min(self.batchPosition, items.count - 1),
                                               lookID: state.lookID, strength: state.strength, usesFaces: state.usesFaces,
                                               light: state.light, recipe: state.recipe, cutout: cutout), id: id)
                self.projects = Projects.list()
                self.showStatus("Project saved")
            } catch {
                Projects.delete(id)
                if !(error is CancellationError) { self.message = "The project could not be saved. \(error.localizedDescription)" }
            }
        }
    }

    private struct ProjectState { var lookID: String; var strength: Double; var usesFaces: Bool; var light: LightEffects; var recipe: CameraLUTRecipe? }

    private func currentProjectState() -> ProjectState {
        ProjectState(lookID: selected, strength: strength, usesFaces: usesFaces, light: light,
                     recipe: selectedLook.flatMap { isColorEditable($0) ? CameraLUTRecipe.recipe(forIdentifier: $0.id) : nil })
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
        guard !exporting, let file = Projects.read(id) else {
            message = "This project could not be opened."
            return
        }
        beginImport {
            var items: [ImportedItem] = []
            for item in file.items {
                switch item.kind {
                case .file:
                    guard let source = Projects.url(of: item, in: id) else { continue }
                    // A copy: the batch deletes what it holds, and the project stays whole.
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                        .appendingPathExtension(source.pathExtension)
                    if (try? FileManager.default.copyItem(at: source, to: copy)) != nil { items.append(.file(copy)) }
                case .library:
                    if let identifier = item.libraryID {
                        items.append(.asset(LibraryItem(id: identifier, isMovie: item.isMovie, duration: 0, pixelWidth: 0, pixelHeight: 0, originalFilename: "")))
                    }
                }
            }
            return items
        }
        let task = importTask
        Task { [weak self] in
            await task?.value
            guard let self, !Task.isCancelled, self.showsEditor else { return }
            await self.applyProjectState(file, id: id)
        }
    }

    func applyProjectState(_ file: ProjectFile, id: String? = nil) async {
        if let recipe = file.recipe, CameraLUTRecipe.isUserEditable(file.lookID) {
            UserLooks.saveRecipe(recipe, forIdentifier: file.lookID)
            recipeRevision += 1
        }
        if looks.contains(where: { $0.id == file.lookID }) || file.lookID == plainLook.id { selected = file.lookID }
        strength = file.strength
        usesFaces = file.usesFaces
        light = file.light
        if file.position > 0, batch.count > file.position { stepItem(file.position) }
        // The chosen part comes back with its looks (a photo only).
        if let saved = file.cutout, let id, batch.count <= 1, video == nil, let mask = Projects.maskImage(in: id) {
            restoreCutout(saved, mask: mask)
        }
    }
}

extension EditorModel {
    func deleteProject(_ id: String) {
        Projects.delete(id)
        projects = Projects.list()
    }
}
