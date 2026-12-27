import CryptoKit
import Foundation
import Security

/// The Filter Market server (server/, docs/community.md). One anonymous account per install: the server's token is kept in
/// the keychain, never in defaults or a URL. Every answer is checked before it is used; an error carries the server's English
/// sentence, which the app shows as it is.
actor MarketClient {
    struct Failure: Error, LocalizedError, Equatable {
        let code: String
        let message: String
        var errorDescription: String? { message }

        static let offline = Failure(code: "offline", message: "The Filter Market can't be reached. Check the connection and try again.")
        static let closed = Failure(code: "closed", message: "The Filter Market opens soon.")
    }

    struct Creator: Codable, Sendable, Hashable {
        /// The maker's account id: blocks and the maker's page go by it, since a nickname can change.
        let id: String?
        let nickname: String
        let country: String
        /// The maker's profile photo, as a path on the market (`/v1/creators/<id>/avatar?v=<n>`): nil when there is none, when
        /// it was hidden, or from an older server. Kept changeable so a photo the person reported goes from their screen at once.
        var avatar: String? = nil
    }

    struct Filter: Codable, Sendable, Identifiable, Hashable {
        let id: String
        let name: String
        let displayName: String
        let city: String
        let cityId: Int
        let cityCountry: String
        let official: Bool
        var creator: Creator
        let baseId: String?
        /// Colour steps, folds or local tone: drawn only by iPhones with high performance on.
        let advanced: Bool?
        var likes: Int
        let uses: Int
        var liked: Bool?
        let createdAt: Int
        let photos: Photos
        struct Photos: Codable, Sendable, Hashable { let after: String; let before: String }
        /// Points the first Get costs: 0 for a look by the BOKKI team, else 200 (2026-11-21). Nil from an older server.
        var price: Int? = nil
        /// The viewer's own look, or one they got before: Get again costs nothing.
        var owned: Bool? = nil
    }

    /// A filter with its recipe, as brought down to be used.
    struct Download: Decodable, Sendable {
        let id: String
        let name: String
        let displayName: String
        let creator: Creator
        let baseId: String?
        let recipe: AnyRecipe
    }

    /// The recipe as JSON: decoded into the engine's type by the caller (and cleaned there).
    struct AnyRecipe: Decodable, Sendable {
        let data: Data
        init(from decoder: Decoder) throws {
            let value = try JSONValue(from: decoder)
            data = try JSONEncoder().encode(value)
        }
    }

    struct Page: Decodable, Sendable {
        let filters: [Filter]
        let next: String?
    }

    struct Points: Codable, Sendable, Equatable { let available: Int; let pending: Int }

    struct Registration: Codable, Sendable, Identifiable, Hashable {
        let id: String
        let filterId: String
        let name: String
        let country: String
        let status: String
        let note: String?
        let shippedVersion: String?
    }

    struct Me: Decodable, Sendable {
        let id: String
        let nickname: String
        let nicknameIsDefault: Bool
        let nicknameChangeableAt: Int
        let country: String
        let acceptedTerms: Bool
        let paid: Bool
        let banned: Bool
        let points: Points
        let unlocks: [String]
        let filters: [Filter]
        let registrations: [Registration]
        /// The accounts this person blocked, kept on the server so a block holds on a new phone.
        var blocked: [String]?
        /// The same accounts with the name each has now, newest block first. Nil from an older server.
        var blockedCreators: [BlockedCreator]?
        /// The newest points earned and spent, newest first. Nil from a server older than the history.
        let history: [PointsEntry]?
        /// The person's own profile photo, as a path on the market; nil when there is none (or from an older server).
        let avatar: String?
    }

    /// A creator this person blocked, as the list of blocked creators shows them.
    struct BlockedCreator: Codable, Sendable, Hashable, Identifiable {
        let id: String
        let nickname: String
        let country: String
    }

    /// One line of the points history.
    struct PointsEntry: Codable, Sendable, Hashable {
        /// like, use, unlock, registration, refund (and anything newer, shown plainly).
        let kind: String
        let points: Int
        /// Seconds since 1970.
        let at: Int
        let availableAt: Int
        /// The look opened with these points.
        let look: String?
        /// The look name a registration asked for.
        let name: String?
    }

    struct CreatorPage: Decodable, Sendable {
        let creator: Creator
        let filters: [Filter]
    }

    private struct Created: Decodable { let id: String; let token: String; let nickname: String; let country: String; let attested: Bool? }
    private struct ErrorBody: Decodable { let error: String; let message: String }

    let base: URL?
    private let session: URLSession
    private let keychain: MarketKeychain
    private let attestor: any DeviceAttesting
    private let attestStore: MarketAttest.Store
    private let attestLimit: TimeInterval
    private let clock: @Sendable () -> Date
    /// How far the server's clock is ahead of this device's, from the last answer's Date header. A signed request carries the
    /// server's time, so a phone whose clock is wrong is not refused for it.
    private var clockOffset: TimeInterval = 0

    init(base: URL? = MarketClient.configuredBase, session: URLSession = .shared, keychain: MarketKeychain = MarketKeychain(),
         attestor: any DeviceAttesting = AppleAttestor(), shelf: PhotoShelf? = .standard,
         attestLimit: TimeInterval = MarketAttest.timeLimit, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.base = base
        self.shelf = shelf
        self.session = session
        self.keychain = keychain
        self.attestor = attestor
        attestStore = MarketAttest.Store(service: keychain.service)
        self.attestLimit = attestLimit
        self.clock = clock
    }

    /// From the app's Info.plist (`BokkiMarketURL`, empty until the server is deployed). A debug build can point elsewhere
    /// with `-BokkiMarketURL http://localhost:8787`.
    static var configuredBase: URL? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-BokkiMarketURL"), i + 1 < args.count { return URL(string: args[i + 1]) }
        #endif
        guard let text = Bundle.main.object(forInfoDictionaryKey: "BokkiMarketURL") as? String, !text.isEmpty,
              let url = URL(string: text), url.scheme == "https" else { return nil }
        return url
    }

    var isOpen: Bool { base != nil }
    var hasAccount: Bool { keychain.token() != nil }

    // MARK: Account

    /// The account being made now, if one is: a second caller waits for it instead of making another account.
    private var creating: Task<Void, Error>?

    /// The account, made now if there is none: with the country and nickname chosen on the first launch (nil: the server's
    /// default name). Callers at the same time share one request (the actor lets a second one in while the first waits).
    func ensureAccount(country: String, nickname: String?) async throws {
        if let creating { return try await creating.value }
        guard keychain.token() == nil else { return }
        var body: [String: Any] = ["country": country]
        if let nickname, !nickname.isEmpty { body["nickname"] = nickname }
        let task = Task { try await self.createAccount(body) }
        creating = task
        defer { creating = nil }
        try await task.value
    }

    private func createAccount(_ body: [String: Any]) async throws {
        var body = body
        let proof = await attempt { try await self.newAttestation() }
        if let proof { body["attest"] = proof.json }
        let created: Created = try await send("POST", "/v1/accounts", json: body, signed: false)
        guard created.token.count == 64, created.token.allSatisfy(\.isHexDigit) else { throw Failure(code: "server", message: "Something went wrong. Try again.") }
        // A token that cannot be kept is an account the person could never use again: say so now, in the market's own error line.
        guard keychain.save(created.token) else {
            throw Failure(code: "keychain", message: "This account could not be saved on this device. Try again.")
        }
        if let proof { keep(proof.keyID, accepted: created.attested == true, token: created.token) }
    }

    func me() async throws -> Me { try await send("GET", "/v1/me") }

    func update(nickname: String? = nil, country: String? = nil, acceptTerms: Bool = false) async throws -> Me {
        var body: [String: Any] = [:]
        if let nickname { body["nickname"] = nickname }
        if let country { body["country"] = country }
        if acceptTerms { body["acceptTerms"] = true }
        return try await send("PUT", "/v1/me", json: body)
    }

    func deleteAccount() async throws {
        struct Done: Decodable { let deleted: Bool }
        let _: Done = try await send("DELETE", "/v1/me")
        keychain.save(nil)
        attestStore.save(nil)
    }

    /// Sets the profile photo: `jpeg` as AvatarPhoto makes it (square, 512 px at most, no metadata). The account comes back.
    func setAvatar(jpeg: Data) async throws -> Me {
        try await send("PUT", "/v1/me/avatar", body: jpeg, contentType: "image/jpeg")
    }

    func removeAvatar() async throws -> Me { try await send("DELETE", "/v1/me/avatar") }

    /// Reports a maker's profile photo, for the same reasons as a look.
    func reportAvatar(creatorID: String, reason: String) async throws {
        struct Done: Decodable { let reported: Bool }
        let _: Done = try await send("POST", "/v1/creators/\(safe(creatorID))/avatar/report", json: ["reason": reason])
    }

    /// The full address of a profile photo the server named, or nil for anything that is not one (another host, another page).
    nonisolated func avatarURL(_ path: String?) -> URL? {
        guard let base, let path else { return nil }
        return Self.avatarURL(path: path, base: base)
    }

    nonisolated static func avatarURL(path: String, base: URL) -> URL? {
        guard path.hasPrefix("/v1/creators/"), let parts = URLComponents(string: path), parts.scheme == nil, parts.host == nil else { return nil }
        let segments = parts.path.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 5, segments[0].isEmpty, segments[1] == "v1", segments[2] == "creators", !segments[3].isEmpty,
              segments[3].allSatisfy(\.isHexDigit), segments[4] == "avatar" else { return nil }
        let versionOK = (parts.queryItems ?? []).allSatisfy { item in
            item.name == "v" && (item.value ?? "").allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
        guard versionOK, parts.fragment == nil else { return nil }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    /// A profile photo's bytes. Kept with the card photos, so a list scrolled again does not download them again.
    func avatar(_ path: String) async throws -> Data {
        guard let url = avatarURL(path) else { throw Failure(code: "photo", message: "The photo can't be shown.") }
        if let kept = photos.value(for: path) { return kept }
        let (data, response) = try await load(URLRequest(url: url))
        guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty, data.count <= AvatarPhoto.maxBytes * 2 else {
            throw Failure(code: "photo", message: "The photo can't be shown.")
        }
        photos.store(data, for: path)
        return data
    }

    func confirmPaid(signedTransaction: String) async throws {
        struct Done: Decodable { let paid: Bool }
        let _: Done = try await send("POST", "/v1/me/paid", json: ["signedTransaction": signedTransaction])
    }

    // MARK: Filters

    func filters(sort: String, cursor: String?) async throws -> Page {
        var path = "/v1/filters?sort=\(sort == "new" ? "new" : "popular")"
        if let cursor, cursor.allSatisfy(\.isNumber) { path += "&cursor=\(cursor)" }
        return try await send("GET", path, optionalSign: true)
    }

    /// One shown filter, as a filter link opens it (`FilterLink`). 404 `notFound` when it was deleted or hidden.
    func filter(_ id: String) async throws -> Filter {
        guard FilterLink.isFilterID(id) else { throw Failure(code: "notFound", message: "That filter is gone.") }
        // With the account when there is one (the server then knows what the viewer got); a link works without one.
        return try await send("GET", "/v1/filters/\(id)", signed: false, optionalSign: true)
    }

    func creator(_ id: String) async throws -> CreatorPage {
        try await send("GET", "/v1/creators/\(safe(id))", optionalSign: true)
    }

    func block(_ id: String, _ on: Bool) async throws {
        struct Done: Decodable { let blocked: Bool }
        let _: Done = try await send(on ? "PUT" : "DELETE", "/v1/blocks/\(safe(id))")
    }

    /// A card's photo. The last few dozen stay in memory, so scrolling back or opening a card again does not download it
    /// again, and every one is kept on the phone (`PhotoShelf`), so the market opens with its photos the next time too. A
    /// filter's photos never change; the list leaves out a hidden or deleted filter, so its kept photo is not asked for.
    func photo(_ path: String) async throws -> Data {
        guard let base, path.hasPrefix("/v1/filters/"), let url = URL(string: path, relativeTo: base) else { throw Failure.closed }
        if let kept = photos.value(for: path) { return kept }
        let key = base.absoluteString + path
        if let kept = shelf?.read(key) {
            photos.store(kept, for: path)
            return kept
        }
        let (data, response) = try await load(URLRequest(url: url))
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { throw Failure(code: "photo", message: "The photo can't be shown.") }
        photos.store(data, for: path)
        shelf?.write(data, for: key)
        return data
    }

    private var photos = PhotoMemo(budget: 24_000_000)
    private let shelf: PhotoShelf?

    func like(_ id: String, _ on: Bool) async throws -> Int {
        struct Liked: Decodable { let likes: Int; let rekey: Bool? }
        guard on else {
            let liked: Liked = try await send("DELETE", "/v1/filters/\(safe(id))/like")
            return liked.likes
        }
        let path = "/v1/filters/\(safe(id))/like"
        let liked: Liked = try await inTurn {
            let liked: Liked = try await self.send("PUT", path, headers: await self.proofHeaders("PUT", path))
            if liked.rekey == true { await self.dropKey() }
            return liked
        }
        return liked.likes
    }

    /// Records the download (points for the maker, once) and brings the recipe.
    func use(_ id: String) async throws -> Download {
        struct Hint: Decodable { let rekey: Bool? }
        let path = "/v1/filters/\(safe(id))/use"
        return try await inTurn {
            let got: Both<Download, Hint> = try await self.send("POST", path, headers: await self.proofHeaders("POST", path))
            if got.second.rekey == true { await self.dropKey() }
            return got.first
        }
    }

    /// One answer read as two shapes.
    private struct Both<A: Decodable & Sendable, B: Decodable & Sendable>: Decodable, Sendable {
        let first: A
        let second: B
        init(from decoder: Decoder) throws {
            first = try A(from: decoder)
            second = try B(from: decoder)
        }
    }

    // MARK: App Attest

    /// The signed request being sent now, if one is. The server wants each key's counter to arrive in order.
    private var turn: Task<Void, Never>?

    private func inTurn<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let before = turn
        let task = Task { () async throws -> T in
            await before?.value
            return try await work()
        }
        turn = Task { _ = try? await task.value }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private struct Attestation {
        let keyID: String
        let json: [String: String]
    }

    /// Accounts whose offer of a key the server answered in this run: one answer each, so a refusal is not asked again at
    /// every tap. An offer that got no answer is not marked, and a key that is dropped takes its mark with it.
    private var offered: Set<String> = []
    /// When proving the app last failed (`MarketAttest.backsOff`).
    private var attestFailedAt: Date?

    /// Runs an attestation step within the time limit. Nil where there is no App Attest, while backing off, and when the
    /// step fails, takes too long or is cancelled: the request it is for then goes without proof.
    private func attempt<T: Sendable>(_ step: @escaping @Sendable () async throws -> T) async -> T? {
        guard attestor.isSupported, !MarketAttest.backsOff(failedAt: attestFailedAt, now: clock()) else { return nil }
        do {
            return try await MarketAttest.within(attestLimit, step)
        } catch is CancellationError {
            return nil
        } catch {
            attestFailedAt = clock()
            return nil
        }
    }

    /// A key's attestation for the server's challenge. Throws where there is none to be had (no network, a server without
    /// device checks, Apple's refusal).
    private func newAttestation() async throws -> Attestation {
        struct Challenge: Decodable { let challenge: String }
        let asked: Challenge = try await send("POST", "/v1/attest/challenge", signed: false)
        // A key Apple could not be asked about last time is used again; any other is new.
        let kept = attestStore.load().flatMap { $0.account == nil ? $0.id : nil }
        var keyID = kept
        do {
            let id: String
            if let kept { id = kept } else { id = try await attestor.generateKey() }
            keyID = id
            try Task.checkCancellation()
            let data = try await attestor.attestKey(id, clientDataHash: MarketAttest.sha256(Data(asked.challenge.utf8)))
            try Task.checkCancellation()
            // Apple attests a key once: it is not to be tried again, whatever happens to this proof.
            if kept != nil { attestStore.save(nil) }
            return Attestation(keyID: id, json: ["keyId": id, "attestation": data.base64EncodedString(), "challenge": asked.challenge])
        } catch {
            // Given up on (out of time, cancelled): nothing is written, as a later attempt may be under way.
            if !Task.isCancelled { attestStore.save(MarketAttest.keepsKey(after: error) ? keyID.map { MarketAttest.Key(id: $0, account: nil) } : nil) }
            throw error
        }
    }

    private func keep(_ keyID: String, accepted: Bool, token: String) {
        attestStore.save(accepted ? MarketAttest.Key(id: keyID, account: accountMark(token)) : nil)
    }

    /// Forgets the key, so that a new one can be offered.
    private func dropKey() {
        attestStore.save(nil)
        if let token = keychain.token() { offered.remove(accountMark(token)) }
    }

    private func accountMark(_ token: String) -> String { MarketAttest.hex(MarketAttest.sha256(Data(token.utf8))) }

    /// The key this account's requests are signed with, made and registered now if there is none; nil when the server has
    /// turned this account's offer down.
    private func registeredKey(_ token: String) async throws -> String? {
        let mark = accountMark(token)
        if let kept = attestStore.load(), kept.account == mark { return kept.id }
        guard !offered.contains(mark) else { return nil }
        let proof = try await newAttestation()
        struct Done: Decodable { let attested: Bool }
        let done: Done = try await send("POST", "/v1/me/attest", json: proof.json)
        offered.insert(mark)
        keep(proof.keyID, accepted: done.attested, token: token)
        return done.attested ? proof.keyID : nil
    }

    /// The headers that sign a request with no body; empty when it can't be signed.
    private func proofHeaders(_ method: String, _ path: String) async -> [String: String] {
        guard let token = keychain.token() else { return [:] }
        return await attempt { try await self.signedHeaders(method, path, token: token) } ?? [:]
    }

    private func signedHeaders(_ method: String, _ path: String, token: String) async throws -> [String: String] {
        guard let keyID = try await registeredKey(token) else { return [:] }
        try Task.checkCancellation()
        let time = Self.signingTime(device: clock(), offset: clockOffset)
        let text = MarketAttest.signedText(method: method, path: path, body: Data(), token: token, time: time)
        do {
            let assertion = try await attestor.generateAssertion(keyID, clientDataHash: MarketAttest.sha256(Data(text.utf8)))
            return ["X-Bokki-Key": keyID, "X-Bokki-Time": String(time), "X-Bokki-Assertion": assertion.base64EncodedString()]
        } catch {
            if !Task.isCancelled, !MarketAttest.keepsKey(after: error) { dropKey() }
            throw error
        }
    }

    func report(_ id: String, reason: String) async throws {
        struct Done: Decodable { let reported: Bool }
        let _: Done = try await send("POST", "/v1/filters/\(safe(id))/report", json: ["reason": reason])
    }

    func delete(_ id: String) async throws {
        struct Done: Decodable { let deleted: Bool }
        let _: Done = try await send("DELETE", "/v1/filters/\(safe(id))")
    }

    /// Shares a look: the city it is named after, the bundled look it stands on, its recipe, and the two preview photos.
    func upload(cityId: Int, baseId: String?, recipe: Data, after: Data, before: Data) async throws -> Filter {
        var meta: [String: Any] = ["cityId": cityId, "recipe": try JSONSerialization.jsonObject(with: recipe)]
        if let baseId { meta["baseId"] = baseId }
        let boundary = "bokki-\(UUID().uuidString)"
        var body = Data()
        func part(_ name: String, filename: String? = nil, type: String, _ data: Data) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"".utf8))
            if let filename { body.append(Data("; filename=\"\(filename)\"".utf8)) }
            body.append(Data("\r\nContent-Type: \(type)\r\n\r\n".utf8))
            body.append(data)
            body.append(Data("\r\n".utf8))
        }
        part("meta", type: "application/json", try JSONSerialization.data(withJSONObject: meta))
        part("after", filename: "after.jpg", type: "image/jpeg", after)
        part("before", filename: "before.jpg", type: "image/jpeg", before)
        body.append(Data("--\(boundary)--\r\n".utf8))
        return try await send("POST", "/v1/filters", body: body, contentType: "multipart/form-data; boundary=\(boundary)")
    }

    // MARK: Points

    func unlock(_ lookId: String) async throws -> Me { try await send("POST", "/v1/unlocks", json: ["lookId": lookId]) }

    func register(filterId: String, name: String, country: String) async throws -> Registration {
        try await send("POST", "/v1/registrations", json: ["filterId": filterId, "name": name, "country": country])
    }

    func rename(_ id: String, name: String, country: String) async throws -> Registration {
        try await send("PUT", "/v1/registrations/\(safe(id))", json: ["name": name, "country": country])
    }

    // MARK: Plumbing

    /// The time a request is signed with: this device's clock moved by what the server's last answer said it is off by.
    nonisolated static func signingTime(device: Date, offset: TimeInterval) -> Int {
        Int((device.timeIntervalSince1970 + (offset.isFinite ? offset : 0)).rounded())
    }

    /// An HTTP Date header ("Sun, 29 Nov 2026 05:12:00 GMT"); nil for anything else.
    nonisolated static func serverTime(_ header: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: header.trimmingCharacters(in: .whitespaces))
    }

    private func safe(_ id: String) -> String { id.filter { $0.isHexDigit } }

    private func send<T: Decodable>(_ method: String, _ path: String, json: [String: Any]? = nil, body: Data? = nil,
                                    contentType: String? = nil, signed: Bool = true, optionalSign: Bool = false,
                                    headers: [String: String] = [:]) async throws -> T {
        guard let base, let url = URL(string: path, relativeTo: base) else { throw Failure.closed }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let json {
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if signed || optionalSign, let token = keychain.token() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if signed {
            throw Failure(code: "signedOut", message: "Set up your nickname first.")
        }
        let (data, response) = try await load(request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if let error = try? JSONDecoder().decode(ErrorBody.self, from: data) {
                // A token the server no longer knows (the account was deleted elsewhere): start again on the next use.
                if error.error == "signedOut" { keychain.save(nil) }
                throw Failure(code: error.error, message: error.message)
            }
            throw Failure(code: "server", message: "Something went wrong. Try again.")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw Failure(code: "server", message: "Something went wrong. Try again.")
        }
    }

    private func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            let answer = try await session.data(for: request)
            if let header = (answer.1 as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date"), let server = Self.serverTime(header) {
                clockOffset = server.timeIntervalSince(clock())
            }
            return answer
        } catch let error as URLError where error.code == .cancelled {
            // A request that was cancelled (a closed sheet, a newer sort) is not a lost connection.
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw Failure.offline
        }
    }
}

/// Any JSON value, to carry a recipe through without knowing its fields.
enum JSONValue: Codable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

/// The account's token in the keychain, in iCloud Keychain when the person has it on: a new phone on the same Apple Account
/// picks the same account up again (nickname, points, looks), with no sign-in screen. Never in defaults or a URL.
struct MarketKeychain: Sendable {
    var service = "com.bokki.filter.market"

    private var match: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token",
         kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
    }

    private func query(synced: Bool) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "token",
         kSecAttrSynchronizable as String: synced]
    }

    private func read(synced: Bool) -> String? {
        var query = query(synced: synced)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Always the same answer when both kinds are there: the iCloud item first. A phone-only item with the same token is a
    /// leftover and goes; one with another token is kept (it is never the only copy of an account that is lost). A phone-only
    /// item alone is moved to iCloud Keychain when that works, and stays as it is when it does not.
    func token() -> String? {
        let local = read(synced: false)
        if let synced = read(synced: true) {
            if local == synced { SecItemDelete(query(synced: false) as CFDictionary) }
            return synced
        }
        guard let local else { return nil }
        var add = query(synced: true)
        add[kSecValueData as String] = Data(local.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) == errSecSuccess, read(synced: true) == local {
            SecItemDelete(query(synced: false) as CFDictionary)
        }
        return local
    }

    /// Keeps `token` (nil removes it). False when it could not be stored, neither in iCloud Keychain nor on this phone.
    @discardableResult
    func save(_ token: String?) -> Bool {
        SecItemDelete(match as CFDictionary)
        guard let token else { return true }
        var add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                  kSecAttrAccount as String: "token", kSecValueData as String: Data(token.utf8),
                                  kSecAttrSynchronizable as String: true,
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            // Without iCloud Keychain the item stays on this phone.
            add[kSecAttrSynchronizable as String] = false
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return true
    }
}

/// The standard shelf shares a locked index across clients. Seed it once from disk, then
/// account for replacements by their size difference. Only evict enough old files to fit.
final class PhotoShelf: @unchecked Sendable {
    let folder: URL
    let budget: Int
    private let lock = NSLock()
    private var indexed = false
    private var entries: [String: (size: Int, used: Date)] = [:]
    private var bytes = 0

    init(folder: URL, budget: Int) {
        self.folder = folder
        self.budget = budget
    }

    static let standard: PhotoShelf? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        .map { PhotoShelf(folder: $0.appending(path: "MarketPhotos", directoryHint: .isDirectory), budget: 80_000_000) }

    func file(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: digest + ".jpg", directoryHint: .notDirectory)
    }

    private func indexIfNeeded() {
        guard !indexed else { return }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        for url in files where url.pathExtension == "jpg" {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            entries[url.lastPathComponent] = (size, values.contentModificationDate ?? .distantPast)
            bytes += size
        }
        indexed = true
    }

    private func forget(_ name: String) {
        bytes -= entries.removeValue(forKey: name)?.size ?? 0
    }

    func read(_ key: String) -> Data? {
        let url = file(for: key)
        return lock.withLock {
            indexIfNeeded()
            guard let data = try? Data(contentsOf: url), Self.looksLikeJPEG(data) else {
                try? FileManager.default.removeItem(at: url)
                forget(url.lastPathComponent)
                return nil
            }
            entries[url.lastPathComponent]?.used = Date()
            return data
        }
    }

    func write(_ data: Data, for key: String) {
        guard Self.looksLikeJPEG(data), data.count <= budget else { return }
        let files = FileManager.default
        let url = file(for: key)
        lock.withLock {
            do {
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                indexIfNeeded()
                guard indexed else { return }
                let name = url.lastPathComponent
                let old = entries[name]?.size ?? 0
                if bytes - old + data.count > budget {
                    let victims = entries.filter { $0.key != name }.sorted { $0.value.used < $1.value.used }
                    for victim in victims {
                        let path = folder.appendingPathComponent(victim.key)
                        if files.fileExists(atPath: path.path) { try files.removeItem(at: path) }
                        forget(victim.key)
                        if bytes - old + data.count <= budget { break }
                    }
                }
                try data.write(to: url, options: .atomic)
                bytes += data.count - old
                entries[name] = (data.count, Date())
            } catch {
                // The system may purge Caches between operations. Reconcile on the next access.
                indexed = false
                entries.removeAll()
                bytes = 0
            }
        }
    }

    func storedBytes() -> Int {
        lock.withLock { indexIfNeeded(); return bytes }
    }

    nonisolated static func looksLikeJPEG(_ data: Data) -> Bool {
        data.count > 3 && data.prefix(3).elementsEqual([0xFF, 0xD8, 0xFF])
    }
}

/// The market photos fetched lately, by path, up to `budget` bytes; the one used longest ago goes first.
struct PhotoMemo {
    let budget: Int
    private var entries: [String: Data] = [:]
    private var order: [String] = []
    private(set) var bytes = 0

    init(budget: Int) { self.budget = budget }

    var count: Int { entries.count }

    mutating func value(for path: String) -> Data? {
        guard let data = entries[path] else { return nil }
        touch(path)
        return data
    }

    mutating func store(_ data: Data, for path: String) {
        guard data.count <= budget else { return }
        if let old = entries[path] { bytes -= old.count }
        entries[path] = data
        bytes += data.count
        touch(path)
        while bytes > budget, let oldest = order.first {
            order.removeFirst()
            if let gone = entries.removeValue(forKey: oldest) { bytes -= gone.count }
        }
    }

    private mutating func touch(_ path: String) {
        order.removeAll { $0 == path }
        order.append(path)
    }
}
