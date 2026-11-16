import Foundation

/// One export at a time for the whole process: the editor's save and the Shortcuts action both take it.
actor ExportGate {
    static let shared = ExportGate()

    private var held = false

    /// Takes the gate. False when something else holds it; the caller must not export then, and must not call `end()`.
    func begin() -> Bool {
        guard !held else { return false }
        held = true
        return true
    }

    /// Gives the gate back. Only the holder calls it.
    func end() { held = false }

    var isBusy: Bool { held }
}
