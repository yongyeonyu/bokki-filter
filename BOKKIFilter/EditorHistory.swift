import CameraLUTRender
import CoreGraphics
import Foundation
import UIKit

/// Value snapshot of a cut-out for `EditorEditSnapshot`, comparing the immutable `CGImage` mask by identity and all layer settings by value.
struct CutoutSnapshot: Equatable {
    var cutout: Cutout

    static func == (lhs: CutoutSnapshot, rhs: CutoutSnapshot) -> Bool {
        let a = lhs.cutout, b = rhs.cutout
        return a.mask === b.mask
            && a.feather == b.feather
            && a.inside == b.inside
            && a.outside == b.outside
            && a.insideLook?.id == b.insideLook?.id
            && a.outsideLook?.id == b.outsideLook?.id
            && a.style == b.style
    }
}

/// Snapshot of a user-editable look's recipe and finish so colour-editor changes participate in Undo / Redo / Reset.
struct SavedRecipeSnapshot: Equatable {
    var lookID: String
    var recipe: CameraLUTRecipe?
    var finish: UserFinish?
}

/// Snapshot of the loaded photo (and its base preview) so RAW boost redevelopments and Retouch commits participate in Undo / Redo / Reset.
/// Non-destructive edits share the exact same `Photo` reference with zero extra memory.
struct PhotoSnapshot: Equatable {
    var photo: FilterEngine.Photo
    var original: UIImage?

    static func == (lhs: PhotoSnapshot, rhs: PhotoSnapshot) -> Bool {
        lhs.photo.source === rhs.photo.source && lhs.photo.rawDevelop == rhs.photo.rawDevelop
    }
}

/// Complete user-editable state of the open item in `EditorModel`.
struct EditorEditSnapshot: Equatable {
    var selected: String
    var strength: Double
    var usesFaces: Bool
    var light: LightEffects
    var cutout: CutoutSnapshot?
    var lightLayer: LightLayer
    var decoration: Decoration
    var movieTrim: MovieTrim?
    var convertsLog: Bool
    var usesColorReference: Bool
    var customRecipe: SavedRecipeSnapshot?
    var photoState: PhotoSnapshot?

    /// Strips still-empty text boxes (created while the keyboard opens before anything is typed) so cancelled Add Text produces no undo step.
    static func normalized(_ decoration: Decoration) -> Decoration {
        var clean = decoration
        clean.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        return clean
    }
}

/// Per-item Undo, Redo, and Reset stack for the main editor.
struct EditorHistory {
    enum CoalesceKey: Equatable {
        case decorItem(UUID)
        case posterWord
    }

    static let limit = 30
    /// Caps how many distinct pixel buffers (from repeated Retouch commits) history retains at once.
    static let maxDistinctPhotoSources = 3

    private(set) var clean: EditorEditSnapshot?
    private(set) var current: EditorEditSnapshot?
    private(set) var undoStack: [EditorEditSnapshot] = []
    private(set) var redoStack: [EditorEditSnapshot] = []
    private var lastCoalesce: CoalesceKey?

    var canUndo: Bool { !undoStack.isEmpty && current != nil }
    var canRedo: Bool { !redoStack.isEmpty && current != nil }
    var canReset: Bool {
        guard let current, let clean else { return false }
        return current != clean
    }

    mutating func clear() {
        clean = nil
        current = nil
        undoStack = []
        redoStack = []
        lastCoalesce = nil
    }

    /// Starts fresh history when a photo or movie opens. `clean` is the untouched Original state that `Reset` returns to;
    /// `current` is the state as opened (which may already carry a project, batch, CAM capture, or QR look).
    mutating func begin(clean: EditorEditSnapshot, current: EditorEditSnapshot) {
        self.clean = clean
        self.current = current
        self.undoStack = []
        self.redoStack = []
        self.lastCoalesce = nil
    }

    /// Updates the initial baseline (e.g. after a saved project finishes applying its state) while keeping `clean` as Original.
    mutating func rebaseCurrent(_ snapshot: EditorEditSnapshot) {
        if clean == nil { clean = snapshot }
        current = snapshot
        undoStack = []
        redoStack = []
        lastCoalesce = nil
    }

    mutating func breakCoalescing() {
        lastCoalesce = nil
    }

    /// Records a committed edit if anything changed from `current`.
    mutating func record(_ next: EditorEditSnapshot, coalesce: CoalesceKey? = nil) {
        guard let existing = current else {
            clean = next
            current = next
            return
        }
        guard next != existing else { return }
        if let key = coalesce, lastCoalesce == key, !undoStack.isEmpty {
            current = next
            redoStack = []
            return
        }
        undoStack.append(existing)
        if undoStack.count > Self.limit {
            undoStack.removeFirst(undoStack.count - Self.limit)
        }
        current = next
        redoStack = []
        lastCoalesce = coalesce
        trimDistinctPhotos()
    }

    mutating func undo() -> EditorEditSnapshot? {
        guard let current, let previous = undoStack.popLast() else { return nil }
        redoStack.append(current)
        self.current = previous
        lastCoalesce = nil
        return previous
    }

    mutating func redo() -> EditorEditSnapshot? {
        guard let current, let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        self.current = next
        lastCoalesce = nil
        return next
    }

    /// Resets to `clean` and pushes the pre-reset state onto `undoStack` so an accidental Reset is recoverable in one tap.
    mutating func reset() -> EditorEditSnapshot? {
        guard let current, let clean, current != clean else { return nil }
        undoStack.append(current)
        if undoStack.count > Self.limit {
            undoStack.removeFirst(undoStack.count - Self.limit)
        }
        self.current = clean
        redoStack = []
        lastCoalesce = nil
        trimDistinctPhotos()
        return clean
    }

    private mutating func trimDistinctPhotos() {
        while distinctPhotoSourceCount() > Self.maxDistinctPhotoSources, !undoStack.isEmpty {
            // Keep `clean` intact for Reset; drop the oldest undo entries until within the photo buffer budget.
            let before = distinctPhotoSourceCount()
            undoStack.removeFirst()
            if distinctPhotoSourceCount() >= before && undoStack.count <= 1 { break }
        }
    }

    private func distinctPhotoSourceCount() -> Int {
        var seen: Set<ObjectIdentifier> = []
        func visit(_ snap: EditorEditSnapshot?) {
            if let source = snap?.photoState?.photo.source {
                seen.insert(ObjectIdentifier(source))
            }
        }
        visit(clean)
        visit(current)
        undoStack.forEach(visit)
        redoStack.forEach(visit)
        return seen.count
    }
}

extension EditorModel {
    var canUndoEdit: Bool {
        showsEditor && !exporting && !isOpeningItem && importsInFlight == 0 && !comparing && editHistory.canUndo
    }

    var canRedoEdit: Bool {
        showsEditor && !exporting && !isOpeningItem && importsInFlight == 0 && !comparing && editHistory.canRedo
    }

    var canResetEdit: Bool {
        showsEditor && !exporting && !isOpeningItem && importsInFlight == 0 && !comparing && editHistory.canReset
    }

    /// True while a gesture, load, modal sheet, or multi-field mutation is in flight and should commit once at the end.
    var isDeferringEditHistory: Bool {
        !showsEditor
            || isOpeningItem
            || importsInFlight > 0
            || applyingProject
            || restoringEdit
            || restoringHistory
            || combiningHistoryDepth > 0
            || dragging
            || croppingNow
            || trimmingNow
            || cutoutStroking
            || showsCutout
            || showsRetouch
            || tuning != nil
            || decorDesk.interacting
            || decorDesk.liveStroke != nil
    }

    /// Groups multiple property mutations into a single undo step.
    func withCombinedHistoryStep<T>(_ body: () -> T) -> T {
        combiningHistoryDepth += 1
        let result = body()
        combiningHistoryDepth -= 1
        if combiningHistoryDepth == 0 {
            recordEditStep()
        }
        return result
    }

    func makeEditSnapshot() -> EditorEditSnapshot {
        let recipeSnapshot: SavedRecipeSnapshot?
        if CameraLUTRecipe.isUserEditable(selected) {
            recipeSnapshot = SavedRecipeSnapshot(
                lookID: selected,
                recipe: CameraLUTRecipe.recipe(forIdentifier: selected),
                finish: UserFinishes.finish(for: selected)
            )
        } else {
            recipeSnapshot = nil
        }
        let active = activeCutout
        return EditorEditSnapshot(
            selected: selected,
            strength: strength,
            usesFaces: usesFaces,
            light: light,
            cutout: active.map { CutoutSnapshot(cutout: $0) },
            lightLayer: active == nil ? .whole : lightLayer,
            decoration: EditorEditSnapshot.normalized(decorDesk.decoration),
            movieTrim: video == nil ? nil : movieTrim,
            convertsLog: detectedLog == nil ? convertsLog : false,
            usesColorReference: canCorrect ? usesColorReference : false,
            customRecipe: recipeSnapshot,
            photoState: photo.map { PhotoSnapshot(photo: $0, original: original) }
        )
    }

    func makeCleanEditSnapshot(basePhoto: FilterEngine.Photo?, baseOriginal: UIImage?) -> EditorEditSnapshot {
        let defaultFaces = !(basePhoto?.isPoster == true && lookSlate?.adaptive == true)
        let defaultLog = detectedLog == nil ? (lookSlate?.isLog == true && slateInput != nil) : false
        return EditorEditSnapshot(
            selected: plainLook.id,
            strength: 10.0,
            usesFaces: defaultFaces,
            light: .off,
            cutout: nil,
            lightLayer: .whole,
            decoration: Decoration(),
            movieTrim: nil,
            convertsLog: defaultLog,
            usesColorReference: canCorrect ? allows(.chart) : false,
            customRecipe: nil,
            photoState: basePhoto.map { PhotoSnapshot(photo: $0, original: baseOriginal) }
        )
    }

    /// Initializes history for the newly opened item (preserving any auto-applied CAM/QR/batch look as `current` and untouched Original as `clean`).
    func resetEditHistory() {
        guard showsEditor else {
            editHistory.clear()
            return
        }
        let clean = makeCleanEditSnapshot(basePhoto: initialItemPhoto ?? photo, baseOriginal: initialItemOriginal ?? original)
        editHistory.begin(clean: clean, current: makeEditSnapshot())
    }

    /// Re-anchors `current` after project restoration finishes while keeping `clean` at untouched Original for `Reset`.
    func rebaseEditHistoryPreservingClean() {
        guard showsEditor else { return }
        editHistory.rebaseCurrent(makeEditSnapshot())
    }

    func recordEditStep(coalesce: EditorHistory.CoalesceKey? = nil) {
        guard !isDeferringEditHistory else { return }
        if editHistory.current == nil {
            let clean = makeCleanEditSnapshot(basePhoto: initialItemPhoto ?? photo, baseOriginal: initialItemOriginal ?? original)
            editHistory.begin(clean: clean, current: clean)
        }
        editHistory.record(makeEditSnapshot(), coalesce: coalesce)
    }

    func undoEdit() {
        guard canUndoEdit, let target = editHistory.undo() else { return }
        applyEditSnapshot(target)
    }

    func redoEdit() {
        guard canRedoEdit, let target = editHistory.redo() else { return }
        applyEditSnapshot(target)
    }

    func resetAllEdits() {
        guard canResetEdit, let target = editHistory.reset() else { return }
        applyEditSnapshot(target)
    }

    private func applyEditSnapshot(_ snapshot: EditorEditSnapshot) {
        restoringHistory = true
        defer {
            restoringHistory = false
            syncFavorite()
        }

        let hasPro = store.hasPro

        // 1. Restore base photo if RAW boost or Retouch changed it.
        if let targetPhoto = snapshot.photoState,
           photo.map({ PhotoSnapshot(photo: $0, original: original) != targetPhoto }) ?? true {
            rawTask?.cancel()
            photo = targetPhoto.photo
            original = targetPhoto.original
            rawBoostDraft = targetPhoto.photo.rawDevelop?.boostAmount ?? RawDevelopParams.defaultBoost
            thumbnails = [:]
            rawRevision += 1
            let restored = targetPhoto.photo
            Task { await makeThumbnails(restored) }
        }

        // 2. Restore custom/tuned recipe if part of the snapshot.
        if hasPro, let saved = snapshot.customRecipe, hasLook(saved.lookID), CameraLUTRecipe.isUserEditable(saved.lookID) {
            let currentRecipe = CameraLUTRecipe.recipe(forIdentifier: saved.lookID)
            let currentFinish = UserFinishes.finish(for: saved.lookID)
            if currentRecipe != saved.recipe || currentFinish != saved.finish {
                UserLooks.saveRecipe(saved.recipe, forIdentifier: saved.lookID)
                UserLooks.saveFinish(saved.finish, forIdentifier: saved.lookID)
                recipeRevision += 1
                refreshTunedThumbnail()
            }
        }

        // 3. Colour reference & manual Log conversion.
        let targetRef = hasPro && canCorrect ? snapshot.usesColorReference : false
        if canCorrect, usesColorReference != targetRef {
            usesColorReference = targetRef
            referenceChanged()
        }
        if detectedLog == nil, convertsLog != snapshot.convertsLog {
            convertsLog = snapshot.convertsLog
        }

        // 4. Main look, strength, faces, and light/crop/adjust effects.
        let validLook = hasLook(snapshot.selected) ? snapshot.selected : plainLook.id
        let photoOnly = looks.first { $0.id == validLook }?.isPhotoOnly ?? CameraLUTPresets.isPhotoOnly(validLook)
        let nextSelected = (video != nil && photoOnly) ? plainLook.id : validLook
        let framingChanged = video != nil && light.picture?.geometry != (hasPro ? snapshot.light.picture?.geometry : nil)
        let lookChangedOnVideo = video != nil && selected != nextSelected

        selected = nextSelected
        strength = snapshot.strength
        usesFaces = snapshot.usesFaces
        light = hasPro ? snapshot.light : .off

        // 5. Cut-out layers (photos only).
        if hasPro, video == nil, let kept = snapshot.cutout?.cutout {
            var sanitized = kept
            if let inID = sanitized.insideLook?.id, !hasLook(inID) { sanitized.insideLook = plainLook }
            if let outID = sanitized.outsideLook?.id, !hasLook(outID) { sanitized.outsideLook = plainLook }
            if activeCutout.map({ CutoutSnapshot(cutout: $0) != CutoutSnapshot(cutout: sanitized) }) ?? true {
                adoptCutout(sanitized)
            }
            lightLayer = snapshot.lightLayer
        } else if cutoutHasPixels || cutout != nil {
            resetCutout()
        }

        // 6. Decorations & Frosted poster (single photo only).
        if hasPro, canDecorate {
            if decorDesk.decoration != snapshot.decoration {
                decorDesk.decoration = snapshot.decoration
                if let word = snapshot.decoration.poster?.word {
                    decorDesk.posterWord = word
                }
                if let picked = decorDesk.selected, !snapshot.decoration.items.contains(where: { $0.id == picked }) {
                    decorDesk.selected = nil
                }
            }
        } else if !decorDesk.decoration.isEmpty {
            decorDesk.reset()
        }

        // 7. Movie trim & framed composition refresh.
        if video != nil {
            if movieTrim != snapshot.movieTrim {
                movieTrim = snapshot.movieTrim
            }
            if framingChanged || lookChangedOnVideo {
                rebuildFramedMovie()
            }
        }
    }
}
