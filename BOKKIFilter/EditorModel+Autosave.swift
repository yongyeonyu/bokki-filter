import Foundation
import SwiftUI

/// The automatic project being written: its folder, the items it was made for and what has been kept of each.
struct AutosaveSession {
    let id: String
    let sources: [String]
    var stored: [Int: ProjectFile.Item] = [:]
}

/// What was separated or lit is kept by itself, in one project named "Autosave" (PRO, 대표 2026-11-27): it follows the edits,
/// and the next piece of work replaces it.
extension EditorModel {
    nonisolated static let autosaveDelay: Duration = .milliseconds(1500)

    /// Changes whenever there may be something new to keep.
    var autosaveKey: String {
        let busy = importProgress != nil || previewTask != nil
        return "\(opened)|\(batchPosition)|\(selected)|\(strength)|\(usesFaces)|\(light.key)|\(activeCutout?.key ?? "-")|\(busy)|\(store.hasPro)"
    }

    /// There are layers or light effects to lose.
    private func worthKeeping(_ edits: BatchEdits) -> Bool {
        if activeCutout != nil || !light.isEmpty || !edits.common.light.isEmpty { return true }
        return edits.own.values.contains { $0.cutout != nil }
    }

    private var autosaveSources: [String] { batch.isEmpty ? ["open-\(opened)"] : batch.prefix(ProjectFile.itemLimit).map(\.id) }

    /// Writes the automatic project now. Files are copied at once, so it can be called just before they are closed; only items
    /// picked from the library without a file are read in the background first.
    func autosaveNow() {
        guard store.hasPro, showsEditor, importProgress == nil, previewTask == nil, importsInFlight == 0, handover?.left != true else { return }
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
                                        leftOut: all.count - sources.count)
        autosaveTask?.cancel()
        autosaveTask = nil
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
            guard !waiting.isEmpty else { try write(snapshot, session: session); return }
            let writing = session.id
            autosaveTask = Task { [weak self] in
                guard let self else { return }
                do {
                    var session = session
                    for (index, source) in waiting {
                        let item = try await self.keepSource(source, index: index, in: session.id)
                        try Task.checkCancellation()
                        session.stored[index] = item
                        if self.autosave?.id == session.id { self.autosave = session }
                    }
                    try self.write(snapshot, session: session)
                } catch {
                    // A cancelled copy can fail with any error. Its folder goes when no newer write is using it.
                    if Task.isCancelled || error is CancellationError {
                        if self.autosave?.id != writing, Projects.read(writing) == nil { Projects.delete(writing) }
                    } else {
                        self.autosaveStopped(error)
                    }
                }
            }
        } catch {
            autosaveStopped(error)
        }
    }

    private struct AutosaveSnapshot {
        let state: ProjectState
        let edits: BatchEdits
        let ids: [String]
        let position: Int
        let cutout: Cutout?
        let leftOut: Int
    }

    /// A source that can be kept without waiting: a file is copied, a library item is only named. Nil for a pick.
    private func storeNow(_ source: ProjectSource, index: Int, in id: String) throws -> ProjectFile.Item? {
        func copy(_ write: (URL) throws -> Void, ext: String, isMovie: Bool) throws -> ProjectFile.Item {
            let name = "item-\(index).\(ext.isEmpty ? "dat" : ext)"
            let target = Projects.folder(id).appendingPathComponent(name)
            try? FileManager.default.removeItem(at: target)
            try write(target)
            return ProjectFile.Item(kind: .file, file: name, libraryID: nil, isMovie: isMovie)
        }
        switch source {
        case .openPhoto(let data):
            return try copy({ try data.write(to: $0, options: .atomic) }, ext: "img", isMovie: false)
        case .openMovie(let url):
            return try copy({ try FileManager.default.copyItem(at: url, to: $0) }, ext: url.pathExtension.isEmpty ? "mov" : url.pathExtension,
                            isMovie: true)
        case .imported(let item):
            switch item {
            case .file(let url):
                return try copy({ try FileManager.default.copyItem(at: url, to: $0) }, ext: url.pathExtension, isMovie: item.isMovie)
            case .asset(let library):
                return ProjectFile.Item(kind: .library, file: nil, libraryID: library.id, isMovie: library.isMovie)
            case .picker:
                return nil
            }
        }
    }

    private func write(_ snapshot: AutosaveSnapshot, session: AutosaveSession) throws {
        var items: [ProjectFile.Item] = []
        for index in session.sources.indices {
            guard var item = session.stored[index] else { throw CocoaError(.fileReadUnknown) }
            if snapshot.ids.indices.contains(index), let edit = snapshot.edits.own[snapshot.ids[index]] {
                item.edit = try Self.projectEdit(edit, index: index, in: session.id)
            }
            items.append(item)
        }
        let cutout = try snapshot.cutout.map { try Self.writeCutout($0, as: ProjectCutout.maskFile, in: session.id) }
        let state = snapshot.state
        try Projects.write(ProjectFile(name: Projects.autoName, savedAt: Date(), items: items,
                                       position: min(max(snapshot.position, 0), items.count - 1), lookID: state.lookID,
                                       strength: state.strength, usesFaces: state.usesFaces, light: state.light,
                                       recipe: state.recipe, cutout: cutout, rawBoost: state.rawBoost, auto: true,
                                       leftOut: snapshot.leftOut > 0 ? snapshot.leftOut : nil), id: session.id)
        // One automatic project: the one before goes only now that this one is written.
        for other in Projects.list() where other.isAuto && other.id != session.id { Projects.delete(other.id) }
        projects = Projects.list()
        autosaveFailed = false
    }

    /// Said once, until a later write works.
    private func autosaveStopped(_ error: Error) {
        if let session = autosave, Projects.read(session.id) == nil {
            Projects.delete(session.id)
            autosave = nil
        }
        guard !autosaveFailed else { return }
        autosaveFailed = true
        showStatus("Autosave failed. \(error.localizedDescription)", failed: true)
    }
}
