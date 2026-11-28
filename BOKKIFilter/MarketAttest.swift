import CryptoKit
import DeviceCheck
import Foundation
import Security

/// What the market needs from App Attest; tests stand in for the device.
protocol DeviceAttesting: Sendable {
    var isSupported: Bool { get }
    func generateKey() async throws -> String
    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data
}

struct AppleAttestor: DeviceAttesting {
    var isSupported: Bool { DCAppAttestService.shared.isSupported }
    func generateKey() async throws -> String { try await DCAppAttestService.shared.generateKey() }
    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: clientDataHash)
    }
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: clientDataHash)
    }
}

/// App Attest for the Filter Market (docs/community.md): shows the server that a like or a get comes from the app itself.
/// Nothing here ever stops a request. Without proof it goes as before, and the server decides what it earns.
enum MarketAttest {
    static func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    /// What is signed for one request; server/src/attest.js builds the same lines.
    static func signedText(method: String, path: String, body: Data, token: String, time: Int) -> String {
        "\(method)\n\(path)\n\(hex(sha256(body)))\n\(hex(sha256(Data(token.utf8))))\n\(time)"
    }

    /// The service could not be reached: the same key is tried again later. After any other error the key is no use.
    static func keepsKey(after error: Error) -> Bool {
        (error as? DCError)?.code == .serverUnavailable
    }

    /// How long a like, a get or a new account waits for its proof, Apple and the server together.
    static let timeLimit: TimeInterval = 5
    /// After a failed attempt, requests go without proof for this long.
    static let retryAfter: TimeInterval = 5 * 60

    /// Whether an attempt that failed at `failedAt` is too recent to try again. A clock set back does not extend the wait.
    static func backsOff(failedAt: Date?, now: Date) -> Bool {
        guard let failedAt else { return false }
        let since = now.timeIntervalSince(failedAt)
        return since >= 0 && since < retryAfter
    }

    struct TimedOut: Error {}

    /// `work`'s answer if it comes within `seconds`; else `TimedOut`, or `CancellationError` when the caller is cancelled.
    /// The work is then cancelled but not waited for: App Attest's calls do not stop when asked, and a task group would
    /// wait for them.
    static func within<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let (answers, answer) = AsyncStream.makeStream(of: Result<T, any Error>.self)
        let job = Task {
            do { answer.yield(.success(try await work())) } catch { answer.yield(.failure(error)) }
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(seconds))
            answer.yield(.failure(TimedOut()))
        }
        defer {
            job.cancel()
            timer.cancel()
        }
        // The first answer is the one; the stream ends with none when the caller is cancelled.
        for await first in answers { return try first.get() }
        throw CancellationError()
    }

    /// This phone's key, and the account (the token's hash) the server has it for; nil account: not yet accepted.
    struct Key: Codable, Equatable, Sendable {
        var id: String
        var account: String?
    }

    /// Kept on this phone only: a key does not move to another phone, so its name must not either.
    struct Store: Sendable {
        var service: String

        private var match: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
             kSecAttrAccount as String: "attestKey", kSecAttrSynchronizable as String: false]
        }

        func load() -> Key? {
            var query = match
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return try? JSONDecoder().decode(Key.self, from: data)
        }

        func save(_ key: Key?) {
            SecItemDelete(match as CFDictionary)
            guard let key, let data = try? JSONEncoder().encode(key) else { return }
            var add = match
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
