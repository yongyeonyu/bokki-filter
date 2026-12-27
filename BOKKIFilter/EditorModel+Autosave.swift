import Foundation
import SwiftUI

/// The automatic project being written: its folder, the items it was made for and what has been kept of each.
struct AutosaveSession: Sendable {
    let id: String
    let sources: [String]
    /// Where the projects were when it began: the background write finishes there even if that changes meanwhile (tests).
    var root = Projects.root
    var folder: URL { root.appendingPathComponent(id, isDirectory: true) }
    var stored: [Int: ProjectFile.Item] = [:]
    /// "Temp · IMG_1234": found once, on the first write, and kept for this work.
    var name: String?
}

/// What was separated or lit is kept by itself as a temporary project (PRO, 대표 2026-11-27): it follows the edits. Every piece
/// of work keeps its own, named "Temp · <first file name>", until the person deletes it (대표 2026-12-02); before that the next
/// piece of work replaced it.
extension EditorModel {
    nonisolated static let autosaveDelay: Duration = .milliseconds(1500)

    /// Changes whenever there may be something new to keep.
    var autosaveKey: String {
        let busy = isOpeningItem || importsInFlight > 0
        return "\(opened)|\(batchPosition)|\(selected)|\(strength)|\(usesFaces)|\(light.key)|\(activeCutout?.key ?? "-")|\(decorDesk.revision)|\(busy)|\(store.hasPro)|\(logKey)|\(movieTrim?.start ?? -1)|\(movieTrim?.end ?? -1)"
    }

    /// There are layers or light effects to lose.
    private func worthKeeping(_ edits: BatchEdits) -> Bool {
        if activeCutout != nil || !light.isEmpty || !edits.common.light.isEmpty || !decorDesk.decoration.isEmpty { return true }
        return edits.own.values.contains { $0.cutout != nil }
    }

    var autosaveSources: [String] { batch.isEmpty ? ["open-\(opened)"] : batch.prefix(ProjectFile.itemLimit).map(\.id) }

    /// Writes the automatic project now. Files the work was opened from are kept at once (a link, or a copy on another disk), so
    /// it can be called just before they are closed. What is held in memory (an open photo's bytes, the masks, the project file)
    /// and items picked from the library without a file are written in the background. Writes run one after another: a newer
    /// write of the same work replaces one still waiting, and another work's write (the one closing) is let finish first.
    func autosaveNow() {
        guard creatorSource == nil, store.hasPro, !restoringProjectState, !applyingProject, showsEditor, importProgress == nil, previewTask == nil, importsInFlight == 0, handover?.left != true else { return }
        let edits = batchEdits()
        let keys = autosaveSources
        let running = autosave.flatMap { $0.sources == keys ? $0 : nil }
        // Work with nothing separated or lit leaves the last automatic project alone.
        guard running != nil || worthKeeping(edits) else { return }
        let all = projectSources()
        // Like a saved project, it keeps at most `itemLimit` items; how many were left is written down and said when it opens.
        let sources = Array(all.prefix(ProjectFile.itemLimit))
        guard !sources.isEmpty, sources.count == keys.count else { return }
        var session = running ?? AutosaveSession(id: UUID().uuidString, sources: keys)
        let snapshot = AutosaveSnapshot(state: currentProjectState(), edits: edits, ids: batch.map(\.id),
                                        position: batch.isEmpty ? 0 : batchPosition,
                                        cutout: batch.isEmpty && video == nil ? activeCutout : nil,
                                        leftOut: all.count - sources.count, picture: graded)
        let nameSource = tempNameSource()
        let before = autosaveTask
        if running != nil { before?.cancel() }
        do {
            try FileManager.default.createDirectory(at: Projects.folder(session.id), withIntermediateDirectories: true)
            var waiting: [(Int, ProjectSource)] = []
            for (index, source) in sources.enumerated() {
                // A copy that is still there is not made again.
                if let item = session.stored[index], item.kind == .library || Projects.url(of: item, in: session.id) != nil { continue }
                if let item = try storeNow(source, index: index, in: session.id) { session.stored[index] = item }
                else { waiting.append((index, source)) }
            }
            autosave = session
            let writing = session.id, root = session.root
            // Asked for now: the app may be leaving the screen, and the task below starts a moment later.
            let hold = AutosaveHold()
            autosaveTask = Task { [weak self] in
                defer { hold.end() }
                // The one before finishes first, or its clean-up could take away this one.
                await before?.value
                guard let self else { return }
                do {
                    try Task.checkCancellation()
                    var session = session
                    if session.name == nil {
                        let first = await nameSource.resolve()
                        try Task.checkCancellation()
                        session.name = Projects.tempName(firstFile: first, count: all.count, date: Date())
                        if self.autosave?.id == session.id { self.autosave?.name = session.name }
                    }
                    for (index, source) in waiting {
                        let item: ProjectFile.Item?
                        if case .openPhoto(let data) = source { item = try await Self.writeOpenPhoto(data, index: index, inFolder: session.folder) }
                        else { item = try await self.keepSource(source, index: index, in: session.id) }
                        try Task.checkCancellation()
                        session.stored[index] = item
                        if self.autosave?.id == session.id { self.autosave = session }
                    }
                    let file = try await Task.detached(priority: .utility) { try Self.writeFiles(snapshot, session: session) }.value
                    // A newer write of the same work took over while this one was writing: it writes the project file itself.
                    try Task.checkCancellation()
                    try Projects.write(file, toFolder: session.folder)
                    // Every temporary project stays (대표 2026-12-02): the ones before are left as they are.
                    if Projects.root == root { self.projects = Projects.list() }
                    self.autosaveFailed = false
                } catch {
                    // A cancelled copy can fail with any error. Its folder goes when no newer write is using it.
                    if Task.isCancelled || error is CancellationError {
                        if Projects.root == root, self.autosave?.id != writing, Projects.read(writing) == nil { Projects.delete(writing) }
                    } else if Projects.root == root {
                        self.autosaveStopped(error, id: writing)
                    }
                }
            }
        } catch {
            autosaveStopped(error, id: session.id)
        }
    }

    struct AutosaveSnapshot: @unchecked Sendable {
        let state: ProjectState
        let edits: BatchEdits
        let ids: [String]
        let position: Int
        let cutout: Cutout?
        let leftOut: Int
        /// What was on screen, for the card's picture.
        var picture: UIImage?
    }

    /// Where the temporary project's name comes from: the first item of the work.
    func tempNameSource() -> TempNameSource {
        if let first = batch.first {
            switch first {
            case .file(let url): return .file(url.lastPathComponent)
            case .asset(let item): return .library(id: item.id, name: item.originalFilename)
            case .picker(let item): return item.itemIdentifier.map { .library(id: $0, name: "") } ?? .none
            }
        }
        if let video { return .file(video.lastPathComponent) }
        return .none
    }

    /// Kept without waiting: a file is linked in (or copied when the link cannot be made), a library item is only named. Nil
    /// for what is written in the background: an open photo's bytes, a pick.
    private func storeNow(_ source: ProjectSource, index: Int, in id: String) throws -> ProjectFile.Item? {
        func keep(_ url: URL, ext: String, isMovie: Bool) throws -> ProjectFile.Item {
            let name = "item-\(index).\(ext.isEmpty ? "dat" : ext)"
            try Self.linkOrCopy(url, to: Projects.folder(id).appendingPathComponent(name))
            return ProjectFile.Item(kind: .file, file: name, libraryID: nil, isMovie: isMovie)
        }
        switch source {
        case .openPhoto:
            return nil
        case .openMovie(let url):
            return try keep(url, ext: url.pathExtension.isEmpty ? "mov" : url.pathExtension, isMovie: true)
        case .imported(let item):
            switch item {
            case .file(let url):
                return try keep(url, ext: url.pathExtension, isMovie: item.isMovie)
            case .asset(let library):
                return ProjectFile.Item(kind: .library, file: nil, libraryID: library.id, isMovie: library.isMovie)
            case .picker:
                return nil
            }
        }
    }

    /// A second name for the same file costs nothing and stays when the first name is removed; on another disk it is a copy.
    nonisolated static func linkOrCopy(_ source: URL, to target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        do { try FileManager.default.linkItem(at: source, to: target) }
        catch { try FileManager.default.copyItem(at: source, to: target) }
    }

    /// The open photo's bytes, written off the main thread.
    nonisolated static func writeOpenPhoto(_ data: Data, index: Int, inFolder folder: URL) async throws -> ProjectFile.Item {
        let name = "item-\(index).img"
        let target = folder.appendingPathComponent(name)
        try await Task.detached(priority: .utility) { try data.write(to: target, options: .atomic) }.value
        return ProjectFile.Item(kind: .file, file: name, libraryID: nil, isMovie: false)
    }

    /// The masks, and the project file as it is to be written. Off the main thread: a mask is a picture to encode.
    nonisolated static func writeFiles(_ snapshot: AutosaveSnapshot, session: AutosaveSession) throws -> ProjectFile {
        var items: [ProjectFile.Item] = []
        for index in session.sources.indices {
            guard var item = session.stored[index] else { throw CocoaError(.fileReadUnknown) }
            if snapshot.ids.indices.contains(index), let edit = snapshot.edits.own[snapshot.ids[index]] {
                item.edit = try projectEdit(edit, index: index, inFolder: session.folder)
            }
            items.append(item)
        }
        let cutout = try snapshot.cutout.map { try writeCutout($0, as: ProjectCutout.maskFile, inFolder: session.folder) }
        let state = snapshot.state
        if let picture = snapshot.picture { Projects.writeThumbnail(Projects.thumbnailData(picture), toFolder: session.folder) }
        return ProjectFile(name: session.name ?? Projects.autoName, savedAt: Date(), items: items,
                           position: min(max(snapshot.position, 0), items.count - 1), lookID: state.lookID,
                           strength: state.strength, usesFaces: state.usesFaces, light: state.light,
                           recipe: state.recipe, cutout: cutout, rawBoost: state.rawBoost, auto: true,
                           leftOut: snapshot.leftOut > 0 ? snapshot.leftOut : nil, decor: state.decor,
                           rawRecipes: state.rawRecipes, movie: state.movie, adaptiveSeoul: state.adaptiveSeoul,
                           sceneVersion: state.sceneVersion)
    }

    /// Said once, until a later write works.
    private func autosaveStopped(_ error: Error, id: String) {
        if Projects.read(id) == nil {
            Projects.delete(id)
            if autosave?.id == id { autosave = nil }
        }
        guard !autosaveFailed else { return }
        autosaveFailed = true
        showStatus("Autosave failed. \(error.localizedDescription)", failed: true)
    }
}

/// Asks for a little time when the app leaves the screen in the middle of a write, so the automatic project is finished.
@MainActor
final class AutosaveHold {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "BOKKI Filter autosave") { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
