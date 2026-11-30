import Foundation
import Security

/// The latest moment the app has seen, kept so that setting the clock back cannot bring an ended trial back.
///
/// It lives in the keychain, not UserDefaults: the trial itself comes from the App Store and survives a reinstall, so the
/// floor has to survive one too, and a keychain item is not wiped with the app's data or edited by a backup restore.
/// Only the clock is defended here; someone who rewrites the system can still do it, and that is not worth more code.
///
/// The floor follows the clock freely, so a rollback never extends a trial. Two things need a time the App Store has just
/// signed (`trusted`), and only a fresh one: a cached, old time would undo the protection.
/// - A floor that a wrong clock pushed ahead (say to 2030) is lowered to the trusted time when it is ahead of it.
/// - A clock set back is not believed: the decision is the latest of the floor, the clock and the trusted time, and while
///   the clock looks set back (`clockIsSuspect`) and no trusted time is at hand, a running trial counts as over.
struct TimeFloor {
    /// How far the clock may be behind the floor (or the trial's start), or the floor ahead of a trusted time, before it counts
    /// as a clock that was changed. Small: a clock that is right only drifts by seconds, and a bigger allowance would let
    /// someone gain that much at every rollback.
    static let tolerance: TimeInterval = 10 * 60

    var load: () -> Date?
    /// True when the value was stored.
    var save: (Date) -> Bool

    /// The time to decide with: the latest of the remembered floor, `now` and a fresh `trusted` time (after a floor that
    /// was ahead of the trusted time has come down to it). Remembers it.
    @discardableResult
    func advance(_ now: Date, trusted: Date? = nil) -> Date {
        var seen = load()
        if let trusted, let current = seen, current > trusted.addingTimeInterval(Self.tolerance) {
            seen = trusted
            _ = save(trusted)
        }
        // A reading that is not a number is no reading: compared, it would win and stick in the floor for good.
        let latest = [seen, now, trusted].compactMap { $0 }.filter { !$0.timeIntervalSinceReferenceDate.isNaN }.max() ?? now
        if latest != seen { _ = save(latest) }
        return latest
    }

    /// The clock is behind what has been seen already, or behind the trial's start that the App Store gave: it was set
    /// back (or was once set forward). Only a fresh trusted time can say which; until then a running trial counts as over.
    static func clockIsSuspect(clock: Date, floor: Date?, trialStart: Date?) -> Bool {
        if let floor, clock.addingTimeInterval(tolerance) < floor { return true }
        if let trialStart, clock.addingTimeInterval(tolerance) < trialStart { return true }
        return false
    }

    static let keychainService = "com.bokki.filter.clock"

    static func keychainStore(service: String) -> TimeFloor {
        let identity: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                       kSecAttrAccount as String: "latest"]
        // When the keychain refuses (for example errSecMissingEntitlement in an unsigned build) the floor lives in memory
        // for this run: it still defends against a clock change, and nothing crashes or locks anyone out.
        var fallback: Date?
        var useFallback = false
        return TimeFloor(
            load: {
                if useFallback { return fallback }
                var query = identity
                query[kSecReturnData as String] = true
                var item: CFTypeRef?
                guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
                      let text = String(data: data, encoding: .utf8), let seconds = Double(text) else { return fallback }
                return Date(timeIntervalSince1970: seconds)
            },
            save: { date in
                fallback = date
                if saveToKeychain(identity, date) { useFallback = false; return true }
                useFallback = true
                return false
            })
    }

    /// The keychain write on its own; false when the keychain says no.
    static func saveToKeychain(_ identity: [String: Any], _ date: Date) -> Bool {
        let data = Data(String(date.timeIntervalSince1970).utf8)
        let status = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var item = identity
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Whether this process may use the keychain at all (false for unsigned test builds).
    static func keychainIsAvailable() -> Bool {
        let service = "com.bokki.filter.tests.probe.\(UUID().uuidString)"
        defer { deleteKeychain(service: service) }
        let identity: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                       kSecAttrAccount as String: "probe"]
        return saveToKeychain(identity, Date())
    }

    nonisolated(unsafe) static let keychain = keychainStore(service: keychainService)

    /// Removes the stored value; for tests that use their own service name.
    static func deleteKeychain(service: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(query as CFDictionary)
    }

    /// For tests: nothing is remembered between runs.
    static func memory(_ start: Date? = nil) -> TimeFloor {
        var value = start
        return TimeFloor(load: { value }, save: { value = $0; return true })
    }
}
