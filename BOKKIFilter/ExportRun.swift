import UIKit

/// Passes an export's progress on to the screen: never backwards, and nothing once the export is over.
final class ProgressRelay: @unchecked Sendable {
    /// Smaller steps than this are not seen on a bar or in the system's progress view (a thousand units), and a batch of
    /// thousands of photos would otherwise wake the main actor for every one of them. The end (1) always passes.
    static let smallestStep = 0.001

    /// Whether a new value is worth passing on after `highest`.
    static func isWorthReporting(_ value: Double, after highest: Double) -> Bool {
        guard value > highest else { return false }
        return value >= 1 || value - highest >= smallestStep
    }

    private let lock = NSLock()
    private var highest = 0.0
    private var closed = false
    private let apply: @MainActor @Sendable (Double) -> Void

    init(apply: @escaping @MainActor @Sendable (Double) -> Void) { self.apply = apply }

    func report(_ value: Double) {
        let next: Double? = lock.withLock {
            let clamped = min(max(value, 0), 1)
            guard !closed, Self.isWorthReporting(clamped, after: highest) else { return nil }
            highest = clamped
            return clamped
        }
        guard let next else { return }
        Task { @MainActor [self] in
            guard !isClosed else { return }
            apply(next)
        }
    }

    var isClosed: Bool { lock.withLock { closed } }
    func close() { lock.withLock { closed = true } }
}

/// What one save needs from the system while it runs: the screen kept awake and time in the background for as long as the
/// export (and its delivery) takes, and the word that the system took that time back.
@MainActor
final class ExportRun {
    /// Why the background time ended before the export was done; nil while it has not.
    enum Expiry: Equatable {
        /// The ordinary background time ran out.
        case timeLimit
        /// The system's progress view ended the continued task: the person stopped it there, or the system needed the time.
        /// The two cannot be told apart, so the words fit both.
        case stoppedInBackground
    }

    private(set) var expiry: Expiry?
    /// The system ended the background time before the export was done.
    var expired: Bool { expiry != nil }
    let relay: ProgressRelay
    private let cancel: @MainActor () -> Void
    private var coversWithTask = false
    private var keepsAwake = false
    private var shortTask = UIBackgroundTaskIdentifier.invalid

    init(cancel: @escaping @MainActor () -> Void, progress: @escaping @MainActor @Sendable (Double) -> Void) {
        self.cancel = cancel
        relay = ProgressRelay(apply: progress)
    }

    /// A movie or a batch: the phone stays awake and a continued task carries the work on in the background.
    func beginLong(title: String, subtitle: String) {
        keepsAwake = true
        UIApplication.shared.isIdleTimerDisabled = true
        coversWithTask = true
        BackgroundExport.shared.begin(title: title, subtitle: subtitle) { [weak self] reason in
            self?.expire(reason)
        }
    }

    /// A photo: a short ordinary background task is enough.
    func beginShort() {
        // The system calls this on the main thread and wants the task ended before it returns: it is ended right here, and the
        // save is cancelled (it then ends through its normal path).
        shortTask = UIApplication.shared.beginBackgroundTask(withName: "BOKKI Filter save") { [weak self] in
            MainActor.assumeIsolated {
                self?.expire(.timeLimit)
                self?.endShort()
            }
        }
    }

    private func endShort() {
        guard shortTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(shortTask)
        shortTask = .invalid
    }

    private func expire(_ reason: Expiry) {
        if expiry == nil { expiry = reason }
        cancel()
    }

    /// The export and its delivery are over.
    func finish(success: Bool) {
        relay.close()
        if keepsAwake { UIApplication.shared.isIdleTimerDisabled = false }
        if coversWithTask { BackgroundExport.shared.end(success: success) }
        endShort()
    }

    static let expiredMessage = "Saving stopped because BOKKI Filter was in the background too long."
    static let stoppedInBackgroundMessage = "Saving was stopped in the background."

    /// The words for why the background time ended.
    static func message(for expiry: Expiry) -> String {
        switch expiry {
        case .timeLimit: expiredMessage
        case .stoppedInBackground: stoppedInBackgroundMessage
        }
    }
}
