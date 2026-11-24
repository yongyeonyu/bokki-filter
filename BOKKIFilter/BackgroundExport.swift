import BackgroundTasks
import UIKit

/// Keeps a long export (a movie, or a batch) going when the app leaves the screen. On iOS 26 a continued processing task
/// shows the work in the system's progress UI and lets it run on; a short ordinary background task covers the moment
/// before the system has granted it. Neither can be forced: when the task cannot be started the export simply stays a
/// foreground one, as before. When the system ends it (`expirationHandler`) the export is cancelled and cleans up after
/// itself. Same pattern as BOKKI Encoder's `BackgroundEncodingCoordinator`.
@MainActor
final class BackgroundExport {
    static let shared = BackgroundExport()

    /// `BGTaskSchedulerPermittedIdentifiers` carries `com.bokki.filter.export.*`.
    nonisolated static let identifierPrefix = "com.bokki.filter.export"
    /// The one identifier every export submits. A launch handler can't be unregistered, so a new identifier per export would
    /// leave one registered handler behind each time; exports run one at a time, so one identifier, registered once, is enough.
    nonisolated static let identifier = "\(identifierPrefix).run"

    private nonisolated static let flag = Flag()

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isOn: Bool { lock.withLock { value } }
        func set(_ on: Bool) { lock.withLock { value = on } }
    }

    /// True while the system has granted the continued task, so GPU and encoder work may go on in the background.
    nonisolated static var isRunning: Bool { flag.isOn }

    private var identifier: String?
    private var task: AnyObject?
    private var background = UIBackgroundTaskIdentifier.invalid
    private var onExpire: (@MainActor (ExportRun.Expiry) -> Void)?
    private var fraction = 0.0
    private var title = ""

    var isActive: Bool { identifier != nil }

    private nonisolated static let registration = Registration()

    private final class Registration: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var result = false
        /// Runs `attempt` once; later calls return the first result.
        func once(_ attempt: () -> Bool) -> Bool {
            lock.withLock {
                if !done { result = attempt(); done = true }
                return result
            }
        }
        var isRegistered: Bool { lock.withLock { result } }
    }

    /// Registers the launch handler for `identifier`. The system requires this before the app finishes launching (a late call
    /// raises an exception), so the app delegate calls it from `didFinishLaunching`. Safe to call again: only the first call
    /// registers and the same result comes back. False when the identifier is not allowed or the system refuses.
    @discardableResult
    nonisolated static func registerLaunchHandler() -> Bool {
        registration.once {
            guard #available(iOS 26.0, *), isPermittedInBundle else { return false }
            return BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
                guard let continued = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                nonisolated(unsafe) let handed = continued   // given to the main actor once, not used here again
                Task { @MainActor in BackgroundExport.shared.granted(handed) }
            }
        }
    }

    /// Whether the app's Info.plist allows the identifiers; without it registering would be a programming error.
    nonisolated static var isPermittedInBundle: Bool {
        let list = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        return list.contains("\(identifierPrefix).*") || list.contains { $0.hasPrefix(identifierPrefix) }
    }

    /// Starts the background cover for one export. `onExpire` runs when the system takes the time away.
    func begin(title: String, subtitle: String, onExpire: @escaping @MainActor (ExportRun.Expiry) -> Void) {
        guard identifier == nil else { return }
        self.onExpire = onExpire
        self.title = title
        fraction = 0
        let id = Self.identifier
        identifier = id
        // Called on the main thread; the task is given back before the handler returns, or the system ends the app.
        background = UIApplication.shared.beginBackgroundTask(withName: "BOKKI Filter export") { [weak self] in
            MainActor.assumeIsolated { self?.backgroundTimeEnded() }
        }
        guard #available(iOS 26.0, *) else { return }
        guard Self.registration.isRegistered else {
            #if DEBUG
            print("BGTaskScheduler launch handler is not registered; the export stays a foreground one.")
            #endif
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        request.strategy = .queue
        request.requiredResources = []
        // A refused submission is not an error for the person: the export goes on in the foreground.
        try? BGTaskScheduler.shared.submit(request)
    }

    @available(iOS 26.0, *)
    fileprivate func granted(_ continued: BGContinuedProcessingTask) {
        guard identifier != nil else {
            continued.setTaskCompleted(success: true)
            return
        }
        task = continued
        Self.flag.set(true)
        continued.progress.totalUnitCount = 1000
        continued.progress.completedUnitCount = Int64((fraction * 1000).rounded())
        // Ends the continued task: the person stopped it in the system's progress view, or the system took the time back.
        // The task is marked done before the handler returns, and the save is cancelled.
        continued.expirationHandler = { [weak self, weak continued] in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.continuedTaskEnded() }
            } else {
                continued?.setTaskCompleted(success: false)
                Task { @MainActor in self?.continuedTaskEnded(alreadyCompleted: true) }
            }
        }
    }

    func update(fraction value: Double) {
        fraction = min(max(value, 0), 1)
        if #available(iOS 26.0, *), let continued = task as? BGContinuedProcessingTask {
            continued.progress.completedUnitCount = Int64((fraction * 1000).rounded())
        }
    }

    /// New words under the title in the system's progress view ("3 of 12 · about 2 min left").
    func update(subtitle: String) {
        if #available(iOS 26.0, *), let continued = task as? BGContinuedProcessingTask {
            continued.updateTitle(title, subtitle: subtitle)
        }
    }

    /// The short ordinary task ran out of time. It is always given back (or the system ends the app); the export is cancelled
    /// only when no continued task is carrying it.
    private func backgroundTimeEnded() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        if task == nil { expire(.timeLimit) }
    }

    /// The continued task was ended from outside: it is completed now, so `end` does not complete it a second time.
    @available(iOS 26.0, *)
    private func continuedTaskEnded(alreadyCompleted: Bool = false) {
        if let continued = task as? BGContinuedProcessingTask {
            if !alreadyCompleted { continued.setTaskCompleted(success: false) }
            task = nil
            Self.flag.set(false)
        }
        expire(.stoppedInBackground)
    }

    /// The system wants the time back: the export is cancelled, and ends through the normal path.
    private func expire(_ reason: ExportRun.Expiry) {
        let handler = onExpire
        handler?(reason)
    }

    /// The export is over (finished, failed or cancelled).
    func end(success: Bool) {
        guard let id = identifier else { return }
        identifier = nil
        onExpire = nil
        Self.flag.set(false)
        if #available(iOS 26.0, *) {
            if let continued = task as? BGContinuedProcessingTask {
                if success { continued.progress.completedUnitCount = continued.progress.totalUnitCount }
                continued.setTaskCompleted(success: success)
            }
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
        task = nil
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }
}
