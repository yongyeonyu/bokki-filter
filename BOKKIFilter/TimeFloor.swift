import Foundation
import Security

/// The latest moment the app has seen, kept so that setting the clock back cannot bring an ended trial back.
///
/// It lives in the keychain, not UserDefaults: the trial itself comes from the App Store and survives a reinstall, so the
/// floor has to survive one too, and a keychain item is not wiped with the app's data or edited by a backup restore.
/// Only the clock is defended here; someone who rewrites the system can still do it, and that is not worth more code.
///
/// The floor follows the clock freely, so a rollback never extends a trial. The one repair: a floor that a wrong clock pushed
/// far ahead (say to 2030) is lowered when the caller has a *fresh* time from the App Store that proves it is ahead.
/// The caller must only pass a time it has just fetched from the App Store; a cached, old one would undo the protection.
struct TimeFloor {
    /// How far ahead of the trusted time the floor may be before it counts as pushed by a wrong clock.
    static let tolerance: TimeInterval = 2 * 24 * 60 * 60

    var load: () -> Date?
    /// True when the value was stored.
    var save: (Date) -> Bool

    /// The time to decide with: `now`, or the remembered floor when the clock has gone backwards. Remembers the later of the two.
    @discardableResult
    func advance(_ now: Date, trusted: Date? = nil) -> Date {
        var seen = load()
        if let trusted, let current = seen, current > trusted.addingTimeInterval(Self.tolerance) {
            seen = trusted
            _ = save(trusted)
        }
        if let seen, seen >= now { return seen }
        _ = save(now)
        return now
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

    static let keychain = keychainStore(service: keychainService)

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
