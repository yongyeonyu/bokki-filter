import BOKKIBYOA
import Foundation
import Security
#if os(iOS)
import DeviceCheck
#endif

protocol FilterDeviceEnrolling: Sendable {
    var connection: AgentConnection { get }
    func identity() async throws -> FilterDeviceIdentityStore.Record
    func session() throws -> BYOAHub?
    func saveSession(_ hub: BYOAHub, account: UUID) throws
    func forgetSession(account: UUID) throws
    func forgetIdentity(account: UUID) throws
    func issueTicket(keyID: String) async throws -> String
    func connectHub(ticket: String) async throws -> BYOAHub
    func validateSession(_ hub: BYOAHub) async throws
}

/// The only allowed operation is acknowledging a preview already rendered locally.
/// No account may be inferred from the anonymous Market token or an incoming link.
actor FilterPreviewAgent {
    struct Identity: Sendable {
        let connection: AgentConnection
        let account: UUID
    }

    struct Offer {
        private let conversation = UUID()
        private(set) var proposal: AgentProposal?
        private var localRevision: String?
        private var revision = 0

        mutating func update(_ key: String?) {
            guard key != localRevision else { return }
            localRevision = key
            revision += 1
            proposal = key.map { _ in
                AgentProposal(conversation: conversation, command: UUID(), target: UUID(),
                              options: UUID(), revision: revision, tool: "preview_look")
            }
        }

        func permits(_ job: AgentStatus) -> Bool {
            job.phase == .accepted && job.progress == 0 && job.result == nil && job.proposal == proposal
        }

        func matches(_ key: String) -> Bool {
            localRevision == key && proposal != nil
        }
    }

    protocol Service: Sendable {
        func publish(_ offers: [AgentProposal]) async throws
        func inbox() async throws -> [AgentStatus]
        func ready(_ job: AgentStatus) async throws
    }

    nonisolated static let offerRenewalInterval: Duration = .seconds(240)

    nonisolated static func shouldRotateDeviceKey(_ error: Error) -> Bool {
        if let failure = error as? BYOAHub.Failure {
            return failure == .server(401)
        }
        #if os(iOS)
        let nsError = error as NSError
        if nsError.domain == DCErrorDomain {
            return nsError.code == DCError.invalidKey.rawValue || nsError.code == DCError.invalidInput.rawValue
        }
        #endif
        return false
    }

    nonisolated static func isSessionInvalidated(_ error: Error) -> Bool {
        guard let failure = error as? BYOAHub.Failure else { return false }
        return failure == .expired || failure == .server(401)
    }

    private let service: (@Sendable () throws -> (any Service)?)?
    private let clearInvalidSession: (@Sendable () -> Void)?
    private let device: (any FilterDeviceEnrolling)?
    private let now: @Sendable () -> ContinuousClock.Instant
    private var connecting = false
    private var offer = Offer()
    private var publishedProposal: AgentProposal?
    private var publishedAt: ContinuousClock.Instant?
    private var acknowledged: UUID?
    private var syncing = false
    private var refreshRequested = false

    // Only the signed production bundle with an explicit build-time hub host can enroll.
    init(identity: Identity? = nil) {
        now = { ContinuousClock.now }
        if let identity {
            device = nil
            service = { try HubKeychain.load(identity.connection, account: identity.account) }
            clearInvalidSession = { try? HubKeychain.forget(identity.connection, account: identity.account) }
        } else if let store = FilterDeviceIdentityStore.configured {
            device = store
            service = { try store.session() }
            clearInvalidSession = { try? store.forgetCurrentSession() }
        } else {
            device = nil
            service = nil
            clearInvalidSession = nil
        }
    }

    #if DEBUG
    init(testService: any Service, now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        device = nil
        service = { testService }
        clearInvalidSession = nil
        self.now = now
    }

    init(testDevice: any FilterDeviceEnrolling, now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        device = testDevice
        service = { try testDevice.session() }
        clearInvalidSession = {
            if let record = try? testDevice.session() {
                _ = record
            }
        }
        self.now = now
    }
    #endif

    var canConnect: Bool { device != nil }

    /// Invoked only after the person confirms device enrollment in the AI Agents screen.
    func connect(approved: Bool) async throws -> BYOAHub {
        guard approved else { throw BYOAHub.Failure.declined }
        guard let device, !connecting else { throw BYOAHub.Failure.blocked }
        try Task.checkCancellation()
        connecting = true
        defer { connecting = false }

        var identity = try await device.identity()
        var hadSavedSession = false
        if let saved = try device.session() {
            hadSavedSession = true
            do {
                try await device.validateSession(saved)
                return saved
            } catch where Self.isSessionInvalidated(error) {
                try device.forgetSession(account: identity.account)
            }
        }
        try Task.checkCancellation()
        let ticket: String
        do {
            ticket = try await device.issueTicket(keyID: identity.keyID)
        } catch where Self.shouldRotateDeviceKey(error) {
            // An App Attest key generated under a development build or left half-attested
            // cannot attest in production; rotate once to a fresh hardware key.
            try device.forgetIdentity(account: identity.account)
            publishedProposal = nil
            publishedAt = nil
            try Task.checkCancellation()
            identity = try await device.identity()
            do {
                ticket = try await device.issueTicket(keyID: identity.keyID)
            } catch {
                try? device.forgetIdentity(account: identity.account)
                throw error
            }
        } catch {
            if !hadSavedSession {
                try? device.forgetIdentity(account: identity.account)
            }
            throw error
        }
        try Task.checkCancellation()
        let hub = try await device.connectHub(ticket: ticket)
        do {
            try await device.validateSession(hub)
            try Task.checkCancellation()
            try device.saveSession(hub, account: identity.account)
            publishedProposal = nil
            publishedAt = nil
            return hub
        } catch {
            try? await hub.revoke()
            if !hadSavedSession {
                try? device.forgetIdentity(account: identity.account)
            }
            throw error
        }
    }

    func managementHub() throws -> BYOAHub? {
        try service?() as? BYOAHub
    }

    /// Verifies the stored session against the server and forgets it if expired or revoked (401).
    func validatedManagementHub() async throws -> BYOAHub? {
        guard let session = try managementHub() else { return nil }
        do {
            if let device {
                try await device.validateSession(session)
            } else {
                _ = try await session.discovery()
            }
            return session
        } catch where Self.isSessionInvalidated(error) {
            if let device, let record = try? await device.identity() {
                try? device.forgetSession(account: record.account)
            } else {
                clearInvalidSession?()
            }
            publishedProposal = nil
            publishedAt = nil
            return nil
        }
    }

    func refresh(renderedKey: String?) async throws {
        guard service != nil, !Task.isCancelled else { return }
        offer.update(renderedKey)
        refreshRequested = true
        try await synchronize(checkOnly: false)
    }

    /// Check for an agent accepting an already-published preview without changing the offer.
    func receive(renderedKey: String) async throws -> Bool {
        guard offer.matches(renderedKey), !Task.isCancelled else { return false }
        if offer.proposal?.command == acknowledged { return true }
        try await synchronize(checkOnly: true)
        return offer.matches(renderedKey) && offer.proposal?.command == acknowledged
    }

    private func synchronize(checkOnly: Bool) async throws {
        guard let service else { return }
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            if checkOnly, !refreshRequested, let hub = try service() {
                try await acknowledgeCurrent(using: hub)
            }
            while refreshRequested {
                refreshRequested = false
                guard let hub = try service() else {
                    publishedProposal = nil
                    publishedAt = nil
                    return
                }
                let candidate = offer.proposal
                let instant = now()
                let needsRenewal = publishedAt.map { instant - $0 >= Self.offerRenewalInterval } ?? true
                if candidate != publishedProposal || candidate == nil || needsRenewal {
                    try await hub.publish(candidate.map { [$0] } ?? [])
                    publishedProposal = candidate
                    publishedAt = candidate == nil ? nil : instant
                }
                guard candidate == offer.proposal else { continue }
                try await acknowledgeCurrent(using: hub)
            }
        } catch where Self.isSessionInvalidated(error) {
            if let device, let record = try? await device.identity() {
                try? device.forgetSession(account: record.account)
            } else {
                clearInvalidSession?()
            }
            publishedProposal = nil
            publishedAt = nil
        }
    }

    private func acknowledgeCurrent(using hub: any Service) async throws {
        guard let candidate = offer.proposal, candidate.command != acknowledged, !Task.isCancelled else { return }
        for job in try await hub.inbox() where offer.permits(job) {
            guard !Task.isCancelled, candidate == offer.proposal else { break }
            try await hub.ready(job)
            if candidate == offer.proposal { acknowledged = job.proposal.command }
            break
            // Deliberately stop at pending. No begin, export or account operations.
        }
    }
}

extension BYOAHub: FilterPreviewAgent.Service {
    func ready(_ job: AgentStatus) async throws {
        _ = try await report(job, .previewReady)
    }
}

/// Independent of Market credentials. The UUID only names a local Keychain session.
struct FilterDeviceIdentityStore: FilterDeviceEnrolling, Sendable {
    struct Record: Codable, Sendable {
        let account: UUID
        let keyID: String
    }

    let connection: AgentConnection

    static var configured: Self? {
        configuration(host: Bundle.main.object(forInfoDictionaryKey: "BokkiBYOAHost") as? String,
                      bundleID: Bundle.main.bundleIdentifier)
    }

    static func configuration(host: String?, bundleID: String?) -> Self? {
        guard bundleID == "com.bokki.filter", let host,
              let connection = AgentConnection(host: host.lowercased()) else { return nil }
        return Self(connection: connection)
    }

    private var marker: String { "BokkiBYOA.install." + connection.host }

    private func query(account: UUID) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.bokki.filter.byoa.device." + connection.host,
         kSecAttrAccount as String: account.uuidString,
         kSecAttrSynchronizable as String: false]
    }

    private func read() throws -> Record? {
        // App Attest keys do not survive reinstall. An old Keychain item is never
        // restored without the matching installation marker in this app container.
        guard let value = UserDefaults.standard.string(forKey: marker),
              let account = UUID(uuidString: value) else { return nil }
        var request = query(account: account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound {
            UserDefaults.standard.removeObject(forKey: marker)
            return nil
        }
        guard status == errSecSuccess, let bytes = item as? Data else {
            throw HubKeychain.Failure.security(status == errSecSuccess ? errSecDecode : status)
        }
        let record = try JSONDecoder().decode(Record.self, from: bytes)
        guard record.account == account else { throw HubKeychain.Failure.security(errSecDecode) }
        return record
    }

    func session() throws -> BYOAHub? {
        guard let saved = try read() else { return nil }
        return try HubKeychain.load(connection, account: saved.account)
    }

    func saveSession(_ hub: BYOAHub, account: UUID) throws {
        try HubKeychain.save(hub, account: account)
    }

    func forgetSession(account: UUID) throws {
        try HubKeychain.forget(connection, account: account)
    }

    func forgetCurrentSession() throws {
        guard let saved = try read() else { return }
        try HubKeychain.forget(connection, account: saved.account)
    }

    func forgetIdentity(account: UUID) throws {
        try? HubKeychain.forget(connection, account: account)
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw HubKeychain.Failure.security(status)
        }
        if UserDefaults.standard.string(forKey: marker) == account.uuidString {
            UserDefaults.standard.removeObject(forKey: marker)
        }
    }

    func issueTicket(keyID: String) async throws -> String {
        try await BYOAHub.deviceTicket(to: connection, product: "filter", keyID: keyID) {
            !Task.isCancelled
        }
    }

    func connectHub(ticket: String) async throws -> BYOAHub {
        try await BYOAHub.connect(to: connection, ticket: ticket)
    }

    func validateSession(_ hub: BYOAHub) async throws {
        _ = try await hub.discovery()
    }

    func identity() async throws -> Record {
        if let record = try read() { return record }
        let key = try await BYOAHub.makeDeviceKey()
        try Task.checkCancellation()
        let record = Record(account: UUID(), keyID: key)
        if let existing = try read() { return existing }
        var fields = query(account: record.account)
        fields[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        fields[kSecValueData as String] = try JSONEncoder().encode(record)
        let status = SecItemAdd(fields as CFDictionary, nil)
        guard status == errSecSuccess else { throw HubKeychain.Failure.security(status) }
        UserDefaults.standard.set(record.account.uuidString, forKey: marker)
        return record
    }
}
