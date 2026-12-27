import BOKKIBYOA
import Foundation
import Security
import StoreKit
#if os(iOS)
import DeviceCheck
#endif

protocol FilterDeviceEnrolling: Sendable {
    var connection: AgentConnection { get }
    func identity() async throws -> FilterDeviceIdentityStore.Record
    func session() async throws -> BYOAHub?
    func saveSession(_ hub: BYOAHub, account: UUID) throws
    func forgetSession(account: UUID) throws
    func forgetIdentity(account: UUID) throws
    func issueTicket(keyID: String) async throws -> String
    func connectHub(ticket: String) async throws -> BYOAHub
    func validateSession(_ hub: BYOAHub) async throws
}

/// Approve or decline an already rendered preview. No media is sent.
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
        func respond(to job: AgentStatus, approve: Bool) async throws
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

    private let service: (@Sendable () async throws -> (any Service)?)?
    private let clearInvalidSession: (@Sendable () -> Void)?
    private let device: (any FilterDeviceEnrolling)?
    private let now: @Sendable () -> ContinuousClock.Instant
    private var sessionRevision = 0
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
            service = { try await HubKeychain.loadValidated(identity.connection, account: identity.account) }
            clearInvalidSession = { try? HubKeychain.forget(identity.connection, account: identity.account) }
        } else if let store = FilterDeviceIdentityStore.configured {
            device = store
            service = { try await store.session() }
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
        service = { try await testDevice.session() }
        clearInvalidSession = nil
        self.now = now
    }
    #endif

    private(set) var trialNotice: String?

    var canConnect: Bool { device != nil }

    /// Invoked only after the person confirms device enrollment in the AI Agents screen.
    func connect(approved: Bool) async throws -> BYOAHub {
        guard approved else { throw BYOAHub.Failure.declined }
        guard let device, !connecting else { throw BYOAHub.Failure.blocked }
        try Task.checkCancellation()
        connecting = true
        defer { connecting = false }

        let store = device as? FilterDeviceIdentityStore
        trialNotice = nil
        var identity = try await device.identity()
        var hadSavedSession = false
        if let saved = try await managementHub() {
            hadSavedSession = true
            let revision = sessionRevision
            do {
                try await device.validateSession(saved)
                try checkSession(revision)
                trialNotice = try await store?.localStatus()
                try checkSession(revision)
                return saved
            } catch where Self.isSessionInvalidated(error) {
                try checkSession(revision)
                try device.forgetSession(account: identity.account)
                resetSessionState()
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
            resetSessionState()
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
            let trial = await FilterDeviceIdentityStore.trial.value
            try Task.checkCancellation()
            let cached = try trial && store != nil ? FilterDeviceIdentityStore.capped(hub, now: Int(Date().timeIntervalSince1970)) : hub
            try device.saveSession(cached, account: identity.account)
            if trial, store != nil { trialNotice = FilterDeviceIdentityStore.notice(cached) }
            resetSessionState()
            return hub
        } catch {
            try? await hub.revoke()
            if !hadSavedSession {
                try? device.forgetIdentity(account: identity.account)
            }
            throw error
        }
    }

    private func checkSession(_ revision: Int) throws {
        try Task.checkCancellation()
        guard revision == sessionRevision else { throw CancellationError() }
    }

    private func invalidateSession(_ revision: Int) async throws {
        try checkSession(revision)
        if let device, let record = try? await device.identity() {
            try checkSession(revision)
            try? device.forgetSession(account: record.account)
        } else {
            clearInvalidSession?()
        }
        resetSessionState()
    }

    // Never let a pending decision or its UUID follow a newly enrolled session.
    private func resetSessionState() {
        sessionRevision += 1
        offer.update(nil)
        publishedProposal = nil
        publishedAt = nil
        acknowledged = nil
    }

    private func restoredService() async throws -> (any Service)? {
        let revision = sessionRevision
        try Task.checkCancellation()
        let restored = try await service?()
        try checkSession(revision)
        return restored
    }

    func managementHub() async throws -> BYOAHub? {
        try await restoredService() as? BYOAHub
    }

    /// Verifies the stored session against the server and forgets it if expired or revoked (401).
    func validatedManagementHub() async throws -> BYOAHub? {
        trialNotice = nil
        let store = device as? FilterDeviceIdentityStore
        let revision = sessionRevision
        do {
            let localStatus = try await store?.localStatus()
            try checkSession(revision)
            guard let session = try await managementHub() else { return nil }
            try checkSession(revision)
            if let device {
                try await device.validateSession(session)
            } else {
                _ = try await session.discovery()
            }
            try checkSession(revision)
            if store != nil, await FilterDeviceIdentityStore.trial.value {
                try checkSession(revision)
                trialNotice = localStatus ?? "TestFlight · Session restored from server"
            }
            return session
        } catch where Self.isSessionInvalidated(error) {
            try await invalidateSession(revision)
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
        guard service != nil else { return }
        let revision = sessionRevision
        guard !syncing else { return }
        syncing = true
        defer { syncing = false }
        do {
            if checkOnly, !refreshRequested, let hub = try await restoredService() {
                try await acknowledgeCurrent(using: hub)
            }
            while refreshRequested {
                refreshRequested = false
                guard let hub = try await restoredService() else {
                    acknowledged = nil
                    publishedProposal = nil
                    publishedAt = nil
                    return
                }
                let candidate = offer.proposal
                let instant = now()
                let needsRenewal = publishedAt.map { instant - $0 >= Self.offerRenewalInterval } ?? true
                if candidate != publishedProposal || candidate == nil || needsRenewal {
                    try await hub.publish(candidate.map { [$0] } ?? [])
                    try checkSession(revision)
                    publishedProposal = candidate
                    publishedAt = candidate == nil ? nil : instant
                }
                guard candidate == offer.proposal else { continue }
                try await acknowledgeCurrent(using: hub)
            }
        } catch where Self.isSessionInvalidated(error) {
            try await invalidateSession(revision)
        }
    }

    func pendingCommand(for key: String) -> UUID? {
        guard offer.matches(key), let command = acknowledged, command == offer.proposal?.command else { return nil }
        return command
    }

    private var deciding = false

    func decide(renderedKey key: String, command: UUID, approve: Bool) async throws {
        let revision = sessionRevision
        guard !deciding, pendingCommand(for: key) == command, let proposal = offer.proposal else {
            throw BYOAHub.Failure.declined
        }
        deciding = true
        defer { deciding = false }
        do {
            guard let hub = try await restoredService(),
                  let job = try await hub.inbox().first(where: { $0.proposal == proposal && $0.phase == .pending && $0.progress == 0 && $0.result == nil })
            else { throw BYOAHub.Failure.declined }
            try checkSession(revision)
            guard pendingCommand(for: key) == command else { throw BYOAHub.Failure.declined }
            try await hub.respond(to: job, approve: approve)
            try checkSession(revision)
        } catch where Self.isSessionInvalidated(error) {
            try await invalidateSession(revision)
            throw error
        }
        guard pendingCommand(for: key) == command else { return }
        acknowledged = nil
        // A finished command cannot be submitted a second time.
        offer.update(nil)
        // A publication retry must not change the confirmed decision.
        try? await refresh(renderedKey: key)
    }

    private func acknowledgeCurrent(using hub: any Service) async throws {
        guard let candidate = offer.proposal, candidate.command != acknowledged, !Task.isCancelled else { return }
        let revision = sessionRevision
        for job in try await hub.inbox() where job.proposal == candidate && job.progress == 0 && job.result == nil {
            guard !Task.isCancelled, candidate == offer.proposal else { break }
            try checkSession(revision)
            // A lost previewReady response may leave this exact offer pending.
            if job.phase == .pending {
                acknowledged = candidate.command
                break
            }
            guard offer.permits(job) else { continue }
            try await hub.ready(job)
            try checkSession(revision)
            if candidate == offer.proposal { acknowledged = job.proposal.command }
            break
        }
    }
}

extension BYOAHub: FilterPreviewAgent.Service {
    func respond(to job: AgentStatus, approve: Bool) async throws {
        guard job.phase == .pending, job.proposal.tool == "preview_look" else { throw Failure.declined }
        if !approve {
            let end = try await report(job, .reject)
            guard end.phase == .rejected else { throw Failure.invalidResponse }
            return
        }
        let started = try await begin(job) { $0 == job.proposal }
        guard started.phase == .running, started.proposal == job.proposal else { throw Failure.invalidResponse }
        let result = UUID()
        let end = try await report(started, .complete(result))
        guard end.phase == .completed, end.result == result else { throw Failure.invalidResponse }
    }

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

    // Only internal TestFlight build 42 exercises an early local deadline.
    // No server token, source session or granted permission is extended here.
    static func capped(_ hub: BYOAHub, now: Int) throws -> BYOAHub {
        let end = now + 120
        guard hub.session.expires > end else { return hub }
        let bytes = try JSONEncoder().encode(hub.session)
        guard var fields = try JSONSerialization.jsonObject(with: bytes) as? [String: Any] else {
            throw BYOAHub.Failure.invalidResponse
        }
        fields["expires"] = end
        let session = try JSONDecoder().decode(BYOAHub.Session.self, from: JSONSerialization.data(withJSONObject: fields))
        return try BYOAHub(connection: hub.connection, session: session)
    }

    static let trial = Task<Bool, Never> {
        #if DEBUG
        return false
        #else
        guard Bundle.main.bundleIdentifier == "com.bokki.filter",
              Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String == "42",
              case .verified(let app)? = try? await AppTransaction.shared else { return false }
        return app.environment == .sandbox
        #endif
    }

    func localStatus() async throws -> String? {
        guard let record = try read(), await Self.trial.value, try read()?.account == record.account else { return nil }
        guard let local = try HubKeychain.load(connection, account: record.account) else { return nil }
        let now = Int(Date().timeIntervalSince1970)
        let capped = try Self.capped(local, now: now)
        if capped.session.expires != local.session.expires {
            try Task.checkCancellation()
            try HubKeychain.save(capped, account: record.account)
        }
        return Self.notice(capped)
    }

    static func notice(_ hub: BYOAHub) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(hub.session.expires))
        return "TestFlight · Local session expires at " + date.formatted(date: .omitted, time: .standard)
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

    func session() async throws -> BYOAHub? {
        guard let saved = try read() else { return nil }
        let hub = try await HubKeychain.loadValidated(connection, account: saved.account)
        try Task.checkCancellation()
        guard try read()?.account == saved.account else { throw CancellationError() }
        return hub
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
