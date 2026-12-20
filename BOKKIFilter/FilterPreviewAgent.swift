import BOKKIBYOA
import Foundation
import Security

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

    private let service: (@Sendable () throws -> (any Service)?)?
    private let device: FilterDeviceIdentityStore?
    private var connecting = false
    private var offer = Offer()
    private var acknowledged: UUID?
    private var syncing = false
    private var refreshRequested = false

    // Only the signed production bundle with an explicit build-time hub host can enroll.
    init(identity: Identity? = nil) {
        if let identity {
            device = nil
            service = { try HubKeychain.load(identity.connection, account: identity.account) }
        } else if let store = FilterDeviceIdentityStore.configured {
            device = store
            service = { try store.session() }
        } else {
            device = nil
            service = nil
        }
    }

    #if DEBUG
    init(testService: any Service) {
        device = nil
        service = { testService }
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

        let identity = try await device.identity()
        if let saved = try device.session() {
            do {
                _ = try await saved.discovery()
                return saved
            } catch BYOAHub.Failure.expired {
                try HubKeychain.forget(device.connection, account: identity.account)
            } catch BYOAHub.Failure.server(401) {
                try HubKeychain.forget(device.connection, account: identity.account)
            }
        }
        try Task.checkCancellation()
        let ticket = try await BYOAHub.deviceTicket(to: device.connection, product: "filter", keyID: identity.keyID) {
            !Task.isCancelled
        }
        try Task.checkCancellation()
        let hub = try await BYOAHub.connect(to: device.connection, ticket: ticket)
        do {
            _ = try await hub.discovery()
            try Task.checkCancellation()
            try HubKeychain.save(hub, account: identity.account)
            return hub
        } catch {
            try? await hub.revoke()
            throw error
        }
    }

    func managementHub() throws -> BYOAHub? {
        try service?() as? BYOAHub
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
        if checkOnly, !refreshRequested, let hub = try service() {
            try await acknowledgeCurrent(using: hub)
        }
        while refreshRequested {
            refreshRequested = false
            guard let hub = try service() else { return }
            let candidate = offer.proposal
            try await hub.publish(candidate.map { [$0] } ?? [])
            guard candidate == offer.proposal else { continue }
            try await acknowledgeCurrent(using: hub)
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
struct FilterDeviceIdentityStore: Sendable {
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
        if status == errSecItemNotFound { return nil }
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
