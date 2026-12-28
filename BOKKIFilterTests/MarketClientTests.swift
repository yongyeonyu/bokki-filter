import CameraLUTRender
import Foundation
import Security
import Testing
import UIKit
@testable import BOKKIFilter

/// Answers like server/src/index.js, from a table of path → (status, JSON). Records what was sent.
final class MarketStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var routes: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var sent: [URLRequest] = []
    nonisolated(unsafe) static var bodies: [Data] = []
    /// The server's clock as its answers' Date header says it; none when nil.
    nonisolated(unsafe) static var date: String?

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "market.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.sent.append(request)
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: buffer.count); if n <= 0 { break }; body.append(buffer, count: n) }
            stream.close()
        }
        Self.bodies.append(body)
        let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
        let (status, json) = Self.routes[key] ?? (404, #"{"error":"notFound","message":"No such page."}"#)
        // -1: the request is cancelled, as when the Task that asked for it is.
        if status == -1 { client?.urlProtocol(self, didFailWithError: URLError(.cancelled)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"].merging(Self.date.map { ["Date": $0] } ?? [:]) { a, _ in a })!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(json.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// A device without App Attest, as the simulator is: on a phone the default `AppleAttestor` would ask Apple first.
struct NoAttestor: DeviceAttesting {
    var isSupported: Bool { false }
    func generateKey() async throws -> String { throw CancellationError() }
    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data { throw CancellationError() }
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data { throw CancellationError() }
}

/// A device that attests: key names are numbered, the proof is the name itself.
final class AttestorStub: DeviceAttesting, @unchecked Sendable {
    var isSupported = true
    var made = 0
    var signedHashes: [Data] = []
    var attestError: Error?
    var assertionError: Error?
    /// How long Apple takes to attest. Like the real call, it does not stop when its task is cancelled.
    var attestDelay: TimeInterval = 0
    func generateKey() async throws -> String { made += 1; return "key\(made)" }
    func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data {
        if attestDelay > 0 {
            let delay = attestDelay
            await withCheckedContinuation { done in DispatchQueue.global().asyncAfter(deadline: .now() + delay) { done.resume() } }
        }
        if let attestError { throw attestError }
        return Data("proof of \(keyID)".utf8)
    }
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data {
        if let assertionError { throw assertionError }
        signedHashes.append(clientDataHash)
        return Data("signed by \(keyID)".utf8)
    }
}

@Suite(.serialized)
struct MarketClientTests {
    private static let filterJSON = #"""
    {"id":"0123456789abcdef01234567","name":"Daegu","displayName":"U_MO_C · Daegu","city":"Daegu","cityId":1835329,"cityCountry":"KR",
     "official":false,"creator":{"id":"aaaaaaaaaaaaaaaaaaaaaaaa","nickname":"U_MO_C","country":"KR"},"baseId":"shotguide-summer_platform","advanced":false,"likes":3,"uses":1,
     "hidden":false,"createdAt":1795100000,"liked":true,
     "photos":{"after":"/v1/filters/0123456789abcdef01234567/photo/after","before":"/v1/filters/0123456789abcdef01234567/photo/before"}}
    """#

    private func client() -> (MarketClient, MarketKeychain) {
        MarketStub.sent = []
        MarketStub.bodies = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MarketStub.self]
        let keychain = MarketKeychain(service: "com.bokki.filter.market.tests.\(UUID().uuidString)")
        return (MarketClient(base: URL(string: "https://market.test")!, session: URLSession(configuration: configuration), keychain: keychain,
                             attestor: NoAttestor()), keychain)
    }

    @Test func anAccountIsMadeOnceAndItsTokenGoesOnlyInTheHeader() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        let token = String(repeating: "ab", count: 32)
        MarketStub.routes = ["POST /v1/accounts": (201, #"{"id":"x","token":"\#(token)","nickname":"CalmOtter482","country":"KR"}"#),
                             "GET /v1/filters": (200, #"{"filters":[\#(Self.filterJSON)],"next":"20"}"#)]
        try await client.ensureAccount(country: "KR", nickname: nil)
        try await client.ensureAccount(country: "KR", nickname: nil)
        #expect(MarketStub.sent.count == 1, "once")
        #expect(keychain.token() == token)
        let page = try await client.filters(sort: "popular", cursor: nil)
        #expect(page.filters.first?.displayName == "U_MO_C · Daegu" && page.next == "20")
        let request = try #require(MarketStub.sent.last)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
        #expect(request.url?.absoluteString.contains(token) == false, "never in the address")
    }

    @Test func twoFirstUsesAtOnceMakeOneAccount() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        let token = String(repeating: "9a", count: 32)
        MarketStub.routes = ["POST /v1/accounts": (201, #"{"id":"x","token":"\#(token)","nickname":"CalmOtter482","country":"KR"}"#)]
        async let first: Void = client.ensureAccount(country: "KR", nickname: nil)
        async let second: Void = client.ensureAccount(country: "KR", nickname: nil)
        async let third: Void = client.ensureAccount(country: "KR", nickname: nil)
        _ = try await (first, second, third)
        #expect(MarketStub.sent.filter { $0.url?.path == "/v1/accounts" }.count == 1, "one account, however many asked at once")
        #expect(keychain.token() == token)
    }

    @Test func aPhoneOnlyTokenIsReadTheSameEveryTimeAndGoesWithSavingNil() throws {
        let keychain = MarketKeychain(service: "com.bokki.filter.market.tests.\(UUID().uuidString)")
        defer { keychain.save(nil) }
        let token = String(repeating: "bc", count: 32)
        let add: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychain.service,
                                  kSecAttrAccount as String: "token", kSecValueData as String: Data(token.utf8),
                                  kSecAttrSynchronizable as String: false]
        #expect(SecItemAdd(add as CFDictionary, nil) == errSecSuccess)
        #expect(keychain.token() == token)
        #expect(keychain.token() == token, "moved to iCloud Keychain or kept here, the same token")
        keychain.save(nil)
        #expect(keychain.token() == nil)
    }

    @Test func aCancelledRequestIsACancellationNotALostConnection() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "cd", count: 32))
        MarketStub.routes = ["GET /v1/me": (-1, "")]
        await #expect(throws: CancellationError.self) { _ = try await client.me() }
    }

    @Test func theServersSentenceIsWhatThePersonReads() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "cd", count: 32))
        MarketStub.routes = ["PUT /v1/me": (429, #"{"error":"nicknameSoon","message":"You can change your nickname once every 30 days."}"#)]
        await #expect(throws: MarketClient.Failure(code: "nicknameSoon", message: "You can change your nickname once every 30 days.")) {
            _ = try await client.update(nickname: "Mia_two")
        }
    }

    @Test func aTokenTheServerNoLongerKnowsIsDropped() async throws {
        let (client, keychain) = client()
        keychain.save(String(repeating: "ef", count: 32))
        MarketStub.routes = ["GET /v1/me": (401, #"{"error":"signedOut","message":"Sign in again."}"#)]
        _ = try? await client.me()
        #expect(keychain.token() == nil)
    }

    @Test func anUploadSendsTheCityTheBaseTheRecipeAndTwoCleanPhotos() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "12", count: 32))
        MarketStub.routes = ["POST /v1/filters": (201, Self.filterJSON)]
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1600)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1600))
        }
        let jpeg = try #require(MarketPhoto.jpeg(from: picture))
        #expect(MarketPhoto.problem(jpeg) == nil, "the server's rules")
        let recipe = try JSONEncoder().encode(CameraLUTRecipe(warmth: 0.03))
        let made = try await client.upload(cityId: 1835329, baseId: "shotguide-summer_platform", recipe: recipe, after: jpeg, before: jpeg)
        #expect(made.city == "Daegu")
        let request = try #require(MarketStub.sent.last)
        #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let body = try #require(MarketStub.bodies.last)
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains(#"name="meta""#) && text.contains(#""cityId":1835329"#) && text.contains("shotguide-summer_platform"))
        #expect(text.contains(#"name="after"; filename="after.jpg""#) && text.contains(#"name="before"; filename="before.jpg""#))
    }

    @Test func aBlockGoesToTheServerByAccountAndTheMakersPageLoads() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "34", count: 32))
        let id = "aaaaaaaaaaaaaaaaaaaaaaaa"
        MarketStub.routes = ["PUT /v1/blocks/\(id)": (200, #"{"blocked":true}"#),
                             "GET /v1/creators/\(id)": (200, #"{"creator":{"id":"\#(id)","nickname":"U_MO_C","country":"KR"},"filters":[\#(Self.filterJSON)]}"#)]
        try await client.block(id, true)
        #expect(MarketStub.sent.last?.httpMethod == "PUT" && MarketStub.sent.last?.url?.path == "/v1/blocks/\(id)")
        let page = try await client.creator(id)
        #expect(page.creator.nickname == "U_MO_C" && page.filters.first?.creator.id == id)
        // An id with anything but hex digits never becomes part of a path.
        try? await client.block("../me", true)
        #expect(MarketStub.sent.last?.url?.path != "/v1/me")
    }

    @Test func theTokenIsKeptForTheNextLaunchAndGoneAfterSavingNil() {
        let keychain = MarketKeychain(service: "com.bokki.filter.market.tests.\(UUID().uuidString)")
        let token = String(repeating: "56", count: 32)
        keychain.save(token)
        #expect(keychain.token() == token)
        keychain.save(String(repeating: "78", count: 32))
        #expect(keychain.token() == String(repeating: "78", count: 32), "replaced, not doubled")
        keychain.save(nil)
        #expect(keychain.token() == nil)
    }

    @Test func aPhotoWithExifIsOneTheServerWouldRefuse() {
        var exif: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x08, 0x45, 0x78, 0x69, 0x66, 0x00, 0x00]
        exif += [0xFF, 0xC0, 0x00, 0x11, 0x08, 0x01, 0x00, 0x01, 0x00, 0x03, 0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xDA]
        #expect(MarketPhoto.problem(Data(exif)) == "metadata")
        #expect(MarketPhoto.problem(Data([0x89, 0x50, 0x4E, 0x47])) == "not a JPEG")
        let clean = MarketPhoto.stripped(Data(exif))
        #expect(clean.map { MarketPhoto.problem($0) } == .some(nil), "the EXIF block taken out")
        #expect(clean?.count == exif.count - 10, "only the 10-byte APP1 segment")
    }

    private static let meJSON = #"{"id":"aaaaaaaaaaaaaaaaaaaaaaaa","nickname":"N","nicknameIsDefault":false,"nicknameChangeableAt":0,"country":"KR","acceptedTerms":true,"paid":false,"banned":false,"points":{"available":0,"pending":0},"unlocks":[],"filters":[],"registrations":[]"#

    @Test func aProfilePhotoIsReadWhenThereAndMissingFromAnOlderServer() throws {
        let old = try JSONDecoder().decode(MarketClient.Me.self, from: Data((Self.meJSON + "}").utf8))
        #expect(old.avatar == nil)
        let set = try JSONDecoder().decode(MarketClient.Me.self, from: Data((Self.meJSON + #","avatar":"/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=3"}"#).utf8))
        #expect(set.avatar == "/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=3")
        let hidden = try JSONDecoder().decode(MarketClient.Me.self, from: Data((Self.meJSON + #","avatar":null}"#).utf8))
        #expect(hidden.avatar == nil)
        let card = try JSONDecoder().decode(MarketClient.Filter.self, from: Data(Self.filterJSON.utf8))
        #expect(card.creator.avatar == nil, "a card from an older server")
        let withPhoto = Self.filterJSON.replacingOccurrences(of: #""country":"KR"}"#, with: #""country":"KR","avatar":"/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=1"}"#)
        #expect(try JSONDecoder().decode(MarketClient.Filter.self, from: Data(withPhoto.utf8)).creator.avatar == "/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=1")
        let page = try JSONDecoder().decode(MarketClient.CreatorPage.self, from: Data(#"{"creator":{"id":"aa","nickname":"U","country":"KR","avatar":"/v1/creators/aa/avatar?v=2"},"filters":[]}"#.utf8))
        #expect(page.creator.avatar == "/v1/creators/aa/avatar?v=2")
    }

    @Test func aProfilePhotoGoesUpAsJPEGBytesAndComesOffAgain() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        let token = String(repeating: "5a", count: 32)
        keychain.save(token)
        MarketStub.routes = ["PUT /v1/me/avatar": (200, Self.meJSON + #","avatar":"/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=4"}"#),
                             "DELETE /v1/me/avatar": (200, Self.meJSON + #","avatar":null}"#)]
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let me = try await client.setAvatar(jpeg: jpeg)
        #expect(me.avatar == "/v1/creators/aaaaaaaaaaaaaaaaaaaaaaaa/avatar?v=4")
        let request = try #require(MarketStub.sent.last)
        #expect(request.httpMethod == "PUT" && request.url?.path == "/v1/me/avatar")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/jpeg")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
        #expect(MarketStub.bodies.last == jpeg, "the bytes as they are, no form around them")
        let gone = try await client.removeAvatar()
        #expect(gone.avatar == nil && MarketStub.sent.last?.httpMethod == "DELETE" && MarketStub.sent.last?.url?.path == "/v1/me/avatar")
    }

    @Test func aRefusedProfilePhotoSaysWhyInTheServersWords() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "6b", count: 32))
        MarketStub.routes = ["PUT /v1/me/avatar": (429, #"{"error":"tooMany","message":"You can change your photo 10 times a day."}"#)]
        await #expect(throws: MarketClient.Failure(code: "tooMany", message: "You can change your photo 10 times a day.")) {
            _ = try await client.setAvatar(jpeg: Data([0xFF, 0xD8]))
        }
    }

    @Test func aProfilePhotoIsReportedByTheMakersAccountWithAReason() async throws {
        let (client, keychain) = client()
        defer { keychain.save(nil) }
        keychain.save(String(repeating: "7c", count: 32))
        let id = "bbbbbbbbbbbbbbbbbbbbbbbb"
        MarketStub.routes = ["POST /v1/creators/\(id)/avatar/report": (200, #"{"reported":true}"#)]
        try await client.reportAvatar(creatorID: id, reason: "sexual")
        let request = try #require(MarketStub.sent.last)
        #expect(request.httpMethod == "POST" && request.url?.path == "/v1/creators/\(id)/avatar/report")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(MarketStub.bodies.last)
        #expect((try JSONSerialization.jsonObject(with: body) as? [String: String]) == ["reason": "sexual"])
        MarketStub.routes = ["POST /v1/creators/\(id)/avatar/report": (400, #"{"error":"self","message":"That's your own photo."}"#)]
        await #expect(throws: MarketClient.Failure(code: "self", message: "That's your own photo.")) {
            try await client.reportAvatar(creatorID: id, reason: "spam")
        }
    }

    @Test func onlyAProfilePhotoPathOnTheMarketBecomesAnAddress() {
        let base = URL(string: "https://market.test")!
        #expect(MarketClient.avatarURL(path: "/v1/creators/abc123/avatar?v=7", base: base)?.absoluteString == "https://market.test/v1/creators/abc123/avatar?v=7")
        #expect(MarketClient.avatarURL(path: "/v1/creators/abc123/avatar", base: base) != nil)
        #expect(MarketClient.avatarURL(path: "https://elsewhere.test/v1/creators/abc/avatar", base: base) == nil, "another host")
        #expect(MarketClient.avatarURL(path: "//elsewhere.test/v1/creators/abc/avatar", base: base) == nil)
        #expect(MarketClient.avatarURL(path: "/v1/creators/../me/avatar", base: base) == nil)
        #expect(MarketClient.avatarURL(path: "/v1/filters/abc/photo/after", base: base) == nil, "a card photo is not a profile photo")
        #expect(MarketClient.avatarURL(path: "/v1/creators/abc/avatar?token=x", base: base) == nil)
        #expect(MarketClient(base: nil).avatarURL("/v1/creators/abc/avatar") == nil, "no market, no address")
    }

    @Test func aProfilePhotoIsFetchedOnceAndAMissingOneIsAnError() async throws {
        let (client, _) = client()
        MarketStub.routes = ["GET /v1/creators/abc/avatar": (200, "JPEGBYTES")]
        let data = try await client.avatar("/v1/creators/abc/avatar?v=1")
        #expect(data == Data("JPEGBYTES".utf8))
        _ = try await client.avatar("/v1/creators/abc/avatar?v=1")
        #expect(MarketStub.sent.count == 1, "kept in memory")
        await #expect(throws: MarketClient.Failure.self) { _ = try await client.avatar("/v1/creators/def/avatar?v=1") }
    }

    @Test func aMarketWithNoServerSaysItOpensSoon() async {
        let closed = MarketClient(base: nil)
        await #expect(throws: MarketClient.Failure.closed) { _ = try await closed.filters(sort: "new", cursor: nil) }
    }

    /// A filter link brings one shown filter, without an account; a deleted or hidden one is the server's 404, and an id
    /// that is not one is refused before anything is sent.
    @Test func aFilterLinkBringsOneFilter() async throws {
        let (client, _) = client()
        MarketStub.routes = ["GET /v1/filters/0123456789abcdef01234567": (200, Self.filterJSON)]
        let filter = try await client.filter("0123456789abcdef01234567")
        #expect(filter.id == "0123456789abcdef01234567" && filter.displayName == "U_MO_C · Daegu")
        #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "Authorization") == nil, "no account needed")
        await #expect(throws: MarketClient.Failure.self) { try await client.filter("fedcba9876543210fedcba98") }
        let sent = MarketStub.sent.count
        await #expect(throws: MarketClient.Failure(code: "notFound", message: "That filter is gone.")) { try await client.filter("../me") }
        #expect(MarketStub.sent.count == sent, "nothing sent for an id that is not one")
    }
}

@MainActor @Suite(.serialized)
struct MarketLooksTests {
    private func sandbox() throws -> () -> Void {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("market-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults, savedUnlocks = MarketUnlocks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        MarketUnlocks.defaults = defaults
        return {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            MarketUnlocks.defaults = savedUnlocks
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test func aBroughtLookShowsItsMakersFlag() throws {
        let restore = try sandbox()
        defer { restore() }
        let seoul = try #require(FilterEngine.loadLooks().first { $0.name == "Seoul" })
        let made = try #require(UserLooks.createDownloaded(marketID: "f1", name: "Daegu", creator: "Ami", creatorCountry: "jp",
                                                           recipe: CameraLUTRecipe(), base: seoul))
        #expect(UserLooks.flag(forLook: made.id) == "🇯🇵", "the maker's country, not the Seoul look's")
        let older = try #require(UserLooks.createDownloaded(marketID: "f2", name: "Busan", creator: "U_MO_C", recipe: CameraLUTRecipe(), base: seoul))
        #expect(UserLooks.flag(forLook: older.id) == nil, "brought before the country was kept: no flag rather than a wrong one")
        let odd = try #require(UserLooks.createDownloaded(marketID: "f3", name: "Ulsan", creator: "X", creatorCountry: "K1",
                                                          recipe: CameraLUTRecipe(), base: nil))
        #expect(UserLooks.flag(forLook: odd.id) == nil, "a country that is not two letters is not kept")
        #expect(UserLooks.flag(forLook: seoul.id) == CameraLUTPresets.flag(forIdentifier: seoul.id), "the app's looks keep their city's flag")
    }

    @Test func aLookFromTheMarketCarriesItsMakersNameIsUsedAsItIsAndFillsTheFreeOne() async throws {
        let restore = try sandbox()
        defer { restore() }
        let seoul = try #require(FilterEngine.loadLooks().first { $0.name == "Seoul" })
        let look = try #require(UserLooks.createDownloaded(marketID: "m1", name: "Daegu", creator: "U_MO_C", recipe: CameraLUTRecipe(warmth: 0.03), base: seoul))
        #expect(look.name == "U_MO_C · Daegu", "the watermark prints this name")
        #expect(Watermark.Spec(lookName: look.name, camera: nil).title == "BOKKI Filter · U_MO_C · Daegu")
        #expect(UserLooks.isDownloaded(look.id) && UserLooks.downloadedCount == 1 && UserLooks.madeCount == 0)
        #expect(UserLooks.createDownloaded(marketID: "m1", name: "Daegu", creator: "U_MO_C", recipe: CameraLUTRecipe(), base: nil) == nil, "not twice")
        #expect(!CustomAllowance.hasRoomToGet(downloaded: UserLooks.downloadedCount, hasPro: false))
        #expect(!CustomAllowance.hasRoomToMake(made: UserLooks.madeCount, hasPro: false), "the free version makes none of its own")
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [look]
        model.selected = look.id
        // Without PRO the editor does not open on it, and nothing is copied.
        model.openColorEditor()
        #expect(model.tuning == nil && model.message == nil && UserLooks.madeCount == 0)
        #expect(model.forkLook(look, recipe: CameraLUTRecipe(warmth: 0.02)) == nil && UserLooks.madeCount == 0)
        // With PRO: never changed itself, the editor opens on it and the first change makes a copy (대표 2026-11-22).
        let pro = EditorModel(store: Store(clock: { Date() }, floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil }),
                              defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        await pro.store.refreshEntitlements()
        pro.looks = FilterEngine.loadLooks() + [look]
        pro.selected = look.id
        pro.openColorEditor()
        #expect(pro.tuning?.id == look.id && !pro.showsPaywall)
        let copy = try #require(pro.forkLook(look, recipe: CameraLUTRecipe(warmth: 0.02)))
        #expect(copy.id != look.id && !UserLooks.isDownloaded(copy.id) && UserLooks.madeCount == 1)
        #expect(CameraLUTRecipe.recipe(forIdentifier: look.id)?.warmth != 0.02, "the look from the Filter Market is untouched")
        #expect(copy.cube?.descriptor.size == look.cube?.descriptor.size, "the copy stands on the same base cube")
        UserLooks.remove(copy.id)
        #expect(!ProLooks.isPro(look), "their one look from the Filter Market saves with the mark")
        #expect(!model.canShare(look), "someone else's look is not shared again")
        UserLooks.remove(look.id)
        #expect(UserLooks.downloadedCount == 0, "removing it frees the one")
    }

    @Test func aLookOpenedWithPointsIsNoLongerPRO() throws {
        let restore = try sandbox()
        defer { restore() }
        let paris = "shotguide-pirate_gold"
        let wasPro = ProLooks.isPro(identifier: paris)
        MarketUnlocks.set([paris, "user-custom-x"])
        #expect(!ProLooks.isPro(identifier: paris))
        #expect(!MarketUnlocks.contains("user-custom-x"), "only bundled looks")
        MarketUnlocks.set([])
        #expect(ProLooks.isPro(identifier: paris) == wasPro)
    }

    @Test func lookMadeHereArePROAndPointsOpenOnlyBundledLooks() throws {
        let restore = try sandbox()
        defer { restore() }
        let paris = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-pirate_gold" })
        let seoul = try #require(FilterEngine.loadLooks().first { $0.name == "Seoul" })
        #expect(ProLooks.isPro(paris))
        let onPro = try #require(UserLooks.createCustom(name: "Daegu", recipe: CameraLUTRecipe(warmth: 0.01), base: paris))
        let onFree = try #require(UserLooks.createCustom(name: "Suwon", recipe: CameraLUTRecipe(warmth: 0.01), base: seoul))
        let fromOriginal = try #require(UserLooks.createCustom(name: "Ulsan", recipe: CameraLUTRecipe(warmth: 0.01)))
        #expect(ProLooks.isPro(onPro) && ProLooks.isPro(onFree) && ProLooks.isPro(fromOriginal), "every look made here is PRO")
        MarketUnlocks.set([paris.id])
        #expect(!ProLooks.isPro(paris) && ProLooks.isPro(onFree), "points open the bundled look, not a custom one")
        MarketUnlocks.set([])
        let brought = try #require(UserLooks.createDownloaded(marketID: "m9", name: "Hwarang", creator: "U_MO_C", recipe: CameraLUTRecipe(warmth: 0.02), base: paris))
        #expect(!ProLooks.isPro(brought), "the one brought is the one the free version keeps")
        for id in [onPro.id, onFree.id, fromOriginal.id, brought.id] { UserLooks.remove(id) }
    }

    @Test func aFreePersonWithALookBroughtAlreadyCannotGetAnotherMadeOnAProLook() async throws {
        let restore = try sandbox()
        defer { restore() }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: false) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        #expect(!store.hasPro)
        // The one they made does not use up the one they may bring.
        let made = try #require(UserLooks.createCustom(name: "Busan", recipe: CameraLUTRecipe()))
        #expect(model.marketBaseProblem("shotguide-pirate_gold") == nil)
        let kept = try #require(UserLooks.createDownloaded(marketID: "m0", name: "Ulsan", creator: "U_MO_C", recipe: CameraLUTRecipe(), base: nil))
        let filter = try JSONDecoder().decode(MarketClient.Filter.self, from: Data("""
        {"id":"0123456789abcdef01234567","name":"Daegu","displayName":"U_MO_C · Daegu","city":"Daegu","cityId":1835329,"cityCountry":"KR",
         "official":false,"creator":{"nickname":"U_MO_C","country":"KR"},"baseId":"shotguide-pirate_gold","likes":0,"uses":0,"hidden":false,
         "createdAt":1795100000,"photos":{"after":"/a","before":"/b"}}
        """.utf8))
        await model.getMarketFilter(filter)
        #expect(model.market.error == CustomAllowance.proBaseMessage("Paris"))
        #expect(UserLooks.downloadedCount == 1, "no second one comes down")
        UserLooks.remove(kept.id); UserLooks.remove(made.id)
    }

    @Test func aFreePersonsFirstLookMayComeFromTheMarketOnAProLookAndIsTheirKeptOne() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await freeModel()
        #expect(model.marketBaseProblem("shotguide-pirate_gold") == nil, "room for their one: a PRO base is fine")
        #expect(model.marketBaseProblem("shotguide-from_a_newer_app") == EditorModel.newerBaseMessage, "a base this app lacks is not")
        try model.adoptMarketDownload(try download(baseId: "shotguide-pirate_gold"))
        let brought = try #require(model.selectedLook)
        #expect(UserLooks.isDownloaded(brought.id) && UserLooks.keptFreeIDs == [brought.id])
        #expect(!ProLooks.isPro(brought), "it saves with the mark like any free look")
        #expect(model.marketBaseProblem("shotguide-pirate_gold") == CustomAllowance.proBaseMessage("Paris"), "a second one is not")
        UserLooks.remove(brought.id)
    }

    private func freeModel() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: false) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    private func download(id: String = "0123456789abcdef01234567", baseId: String?) throws -> MarketClient.Download {
        let base = baseId.map { #""baseId":"\#($0)","# } ?? ""
        return try JSONDecoder().decode(MarketClient.Download.self, from: Data("""
        {"id":"\(id)","name":"Daegu","displayName":"U_MO_C · Daegu","creator":{"nickname":"U_MO_C","country":"KR"},\(base)"recipe":{"warmth":0.03}}
        """.utf8))
    }

    @Test func aLookOnABaseThisAppDoesNotHaveNeedsPRO() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await freeModel()
        #expect(EditorModel.marketBaseIsPro("shotguide-from_a_newer_app", known: false, isPro: false))
        #expect(!EditorModel.marketBaseIsPro("shotguide-summer_platform", known: true, isPro: false))
        #expect(!EditorModel.marketBaseIsPro(nil, known: false, isPro: false), "made from Original")
        #expect(model.marketBaseIsPro("shotguide-from_a_newer_app"), "not a free look with no base")
        #expect(!model.marketBaseIsPro("shotguide-summer_platform"))
        let filter = try JSONDecoder().decode(MarketClient.Filter.self, from: Data("""
        {"id":"0123456789abcdef01234567","name":"Daegu","displayName":"U_MO_C · Daegu","city":"Daegu","cityId":1835329,"cityCountry":"KR",
         "official":false,"creator":{"nickname":"U_MO_C","country":"KR"},"baseId":"shotguide-from_a_newer_app","likes":0,"uses":0,"hidden":false,
         "createdAt":1795100000,"photos":{"after":"/a","before":"/b"}}
        """.utf8))
        await model.getMarketFilter(filter)
        #expect(model.market.error == EditorModel.newerBaseMessage)
        // The download's own base decides too: one that came down on such a base is not made.
        model.market.error = nil
        try model.adoptMarketDownload(try download(baseId: "shotguide-from_a_newer_app"))
        #expect(model.market.error == EditorModel.newerBaseMessage)
        #expect(UserLooks.downloadedCount == 0)
    }

    @Test func aLookAlreadyBroughtIsChosenNotMadeTwice() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await freeModel()
        let seoul = try #require(model.looks.first { $0.name == "Seoul" })
        let have = try #require(UserLooks.createDownloaded(marketID: "0123456789abcdef01234567", name: "Daegu", creator: "U_MO_C",
                                                           recipe: CameraLUTRecipe(warmth: 0.03), base: seoul))
        model.looks.append(have)
        model.market.shows = true
        try model.adoptMarketDownload(try download(baseId: seoul.id))
        #expect(model.selected == have.id && !model.market.shows && model.market.error == nil)
        #expect(UserLooks.downloadedCount == 1)
        // Brought before but not in the list: said plainly, not dropped in silence.
        model.looks.removeAll { $0.id == have.id }
        model.market.shows = true
        try model.adoptMarketDownload(try download(baseId: seoul.id))
        #expect(model.market.error == EditorModel.downloadedHiddenMessage)
        UserLooks.remove(have.id)
    }

    @Test func aLikeOnTheMakersPageShowsThereAndOnTheMarket() async throws {
        let model = await freeModel()
        let filter = try JSONDecoder().decode(MarketClient.Filter.self, from: Data("""
        {"id":"0123456789abcdef01234567","name":"Daegu","displayName":"U_MO_C · Daegu","city":"Daegu","cityId":1835329,"cityCountry":"KR",
         "official":false,"creator":{"id":"aaaaaaaaaaaaaaaaaaaaaaaa","nickname":"U_MO_C","country":"KR"},"likes":2,"uses":0,"hidden":false,"liked":false,
         "createdAt":1795100000,"photos":{"after":"/a","before":"/b"}}
        """.utf8))
        model.market.filters = [filter]
        model.market.creatorFilters = [filter]
        model.updateMarketFilter(filter.id) { $0.liked = true; $0.likes = 3 }
        #expect(model.market.creatorFilters.first?.liked == true && model.market.creatorFilters.first?.likes == 3)
        #expect(model.currentMarketFilter(filter).liked == true, "the next tap unlikes")
        model.removeMarketFilters { $0.id == filter.id }
        #expect(model.market.filters.isEmpty && model.market.creatorFilters.isEmpty, "a report takes it off the maker's page too")
    }

    @Test func aCustomLookNamedAfterACityCanBeShared() async throws {
        let restore = try sandbox()
        defer { restore() }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        let seoul = try #require(model.looks.first { $0.name == "Seoul" })
        let made = try #require(model.forkLook(seoul, recipe: CameraLUTRecipe(warmth: 0.02)))
        #expect(made.name == "Incheon")
        #expect(model.shareCity(for: made)?.id == 1843564)
        #expect(model.canShare(made))
        UserLooks.remove(made.id)
    }
}

@MainActor @Suite(.serialized)
struct ProfileTests {
    @Test func theProfileChecksTheNicknameAndWaitsForTheAccount() async throws {
        let defaults = try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        // Its own empty keychain: a market account left on the phone would send the nickname to the server instead.
        let keychain = MarketKeychain(service: "com.bokki.filter.market.tests.\(UUID().uuidString)")
        let model = EditorModel(defaults: defaults, marketClient: MarketClient(base: URL(string: "https://market.test")!, keychain: keychain,
                                                                               attestor: NoAttestor(), shelf: nil))
        #expect(await !model.marketClient.hasAccount)
        #expect(model.profileNickname.isEmpty, "nothing is asked or set at the start")
        let problem = await model.saveProfile(nickname: "1mia", country: "KR")
        #expect(problem == "Start with a letter.", "a bad nickname comes back as text and nothing is kept")
        #expect(model.pendingNickname == nil)
        let none = await model.saveProfile(nickname: " Mia_ui ", country: "kr")
        #expect(none == nil)
        #expect(model.pendingNickname == "Mia_ui" && model.profileNickname == "Mia_ui", "kept for the first use of the market")
        #expect(model.accountCountry == "KR")
        _ = await model.saveProfile(nickname: "", country: "KR")
        #expect(model.pendingNickname == nil, "blank: one from us")
    }
}

struct RegisteringTests {
    @Test func theReasonALookCantBeRegisteredIsSaidAndNoneWhenItCan() {
        #expect(Registering.block(official: false, requested: false, paid: true, points: Registering.cost) == nil)
        #expect(Registering.block(official: true, requested: false, paid: false, points: 0) == nil)
        #expect(Registering.block(official: false, requested: true, paid: false, points: 0)?.hasPrefix("Already sent") == true)
        #expect(Registering.block(official: false, requested: false, paid: false, points: 999)?.contains("unlock") == true)
        #expect(Registering.block(official: false, requested: false, paid: true, points: 12) == "Needs \(Registering.cost) points. You have 12.")
    }
}

struct PhotoMemoTests {
    @Test func theOneUsedLongestAgoGoesWhenTheBudgetIsFull() {
        var memo = PhotoMemo(budget: 10)
        memo.store(Data(count: 4), for: "a")
        memo.store(Data(count: 4), for: "b")
        #expect(memo.value(for: "a") != nil)  // a is now the newest
        memo.store(Data(count: 4), for: "c")
        #expect(memo.value(for: "b") == nil)
        #expect(memo.value(for: "a") != nil)
        #expect(memo.value(for: "c") != nil)
        #expect(memo.bytes == 8)
    }

    @Test func aPhotoBiggerThanTheBudgetIsNotKeptAndAReplacedOneIsCountedOnce() {
        var memo = PhotoMemo(budget: 10)
        memo.store(Data(count: 11), for: "big")
        #expect(memo.count == 0)
        memo.store(Data(count: 3), for: "a")
        memo.store(Data(count: 5), for: "a")
        #expect(memo.count == 1)
        #expect(memo.bytes == 5)
    }
}

struct PhotoShelfTests {
    private func shelf(budget: Int = 1_000) -> PhotoShelf {
        PhotoShelf(folder: FileManager.default.temporaryDirectory.appending(path: "shelf-\(UUID().uuidString)"), budget: budget)
    }

    private func jpeg(_ size: Int, _ fill: UInt8 = 7) -> Data { Data([0xFF, 0xD8, 0xFF]) + Data(repeating: fill, count: size - 3) }

    @Test func aKeptPhotoComesBackAfterTheClientIsMadeAgain() {
        let first = shelf()
        first.write(jpeg(100), for: "https://market.test/v1/filters/a/photo/after")
        let again = PhotoShelf(folder: first.folder, budget: first.budget)
        #expect(again.read("https://market.test/v1/filters/a/photo/after") == jpeg(100))
        #expect(again.read("https://market.test/v1/filters/a/photo/before") == nil)
        #expect(again.read("https://other.test/v1/filters/a/photo/after") == nil, "another server is another photo")
        try? FileManager.default.removeItem(at: first.folder)
    }

    @Test func onlyJPEGsAreKeptAndABrokenFileIsThrownAway() {
        let s = shelf()
        s.write(Data("<html>".utf8), for: "a")
        #expect(s.read("a") == nil)
        try? FileManager.default.createDirectory(at: s.folder, withIntermediateDirectories: true)
        try? Data("junk".utf8).write(to: s.file(for: "b"))
        #expect(s.read("b") == nil)
        #expect(!FileManager.default.fileExists(atPath: s.file(for: "b").path))
        try? FileManager.default.removeItem(at: s.folder)
    }

    @Test func aFullShelfEvictsOnlyTheLeastRecentlyReadPhoto() {
        let s = shelf(budget: 250)
        s.write(jpeg(100, 1), for: "a")
        s.write(jpeg(100, 2), for: "b")
        #expect(s.storedBytes() == 200)
        #expect(s.read("a") == jpeg(100, 1))
        s.write(jpeg(100, 3), for: "c")
        #expect(s.read("a") == jpeg(100, 1) && s.read("b") == nil)
        s.write(jpeg(125, 4), for: "a")
        #expect(s.storedBytes() == 225)
        #expect(s.read("c") == jpeg(100, 3))
        s.write(jpeg(300), for: "big")
        #expect(s.read("big") == nil, "bigger than the whole shelf")
        try? FileManager.default.removeItem(at: s.folder)
    }
}

struct PointsHistoryTests {
    private func entry(_ kind: String, _ points: Int, at: Int, ready: Int? = nil, look: String? = nil, name: String? = nil) -> MarketClient.PointsEntry {
        MarketClient.PointsEntry(kind: kind, points: points, at: at, availableAt: ready ?? at, look: look, name: name)
    }

    @Test func earnedAndSpentAreSplitNewestFirst() {
        let lines = [entry("like", 10, at: 1), entry("unlock", -200, at: 3, look: "shotguide-pirate_gold"),
                     entry("use", 10, at: 2), entry("refund", 200, at: 4, name: "Seoul Glow")]
        let split = PointsHistory.split(lines)
        #expect(split.earned.map(\.kind) == ["refund", "use", "like"])
        #expect(split.spent.map(\.kind) == ["unlock"])
    }

    @Test func eachLineSaysWhatItWas() {
        let names = { (id: String) -> String? in id == "shotguide-pirate_gold" ? "Paris" : nil }
        #expect(PointsHistory.title(entry("unlock", -200, at: 0, look: "shotguide-pirate_gold"), lookName: names) == "Opened Paris")
        #expect(PointsHistory.title(entry("unlock", -200, at: 0, look: "shotguide-x"), lookName: names) == "Opened shotguide-x")
        #expect(PointsHistory.title(entry("registration", -200, at: 0, name: "Seoul Glow"), lookName: names) == "Registration request: Seoul Glow")
        #expect(PointsHistory.title(entry("like", 10, at: 0), lookName: names) == "A like on your look")
        #expect(PointsHistory.title(entry("test", 5, at: 0), lookName: names) == "Points received")
        #expect(PointsHistory.amount(10) == "+10")
        #expect(PointsHistory.amount(-200) == "-200")
    }

    @Test func pointsStillOnTheWaySayWhenTheyArrive() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(PointsHistory.detail(entry("like", 10, at: 900, ready: 90_000), now: now).contains("arrives"))
        #expect(!PointsHistory.detail(entry("like", 10, at: 900), now: now).contains("arrives"))
    }

    @Test func anOlderServerWithoutHistoryStillDecodes() throws {
        let json = #"{"id":"a","nickname":"N","nicknameIsDefault":false,"nicknameChangeableAt":0,"country":"KR","acceptedTerms":true,"paid":false,"banned":false,"points":{"available":0,"pending":0},"unlocks":[],"filters":[],"registrations":[]}"#
        let me = try JSONDecoder().decode(MarketClient.Me.self, from: Data(json.utf8))
        #expect(me.history == nil)
    }
}

struct MarketPriceTests {
    @Test func getCostsThePriceOnlyTheFirstTimeAndNeverForYourOwn() {
        #expect(EditorModel.getCost(price: 200, owned: false, isMine: false, onThisPhone: false) == 200)
        #expect(EditorModel.getCost(price: 0, owned: false, isMine: false, onThisPhone: false) == 0)
        #expect(EditorModel.getCost(price: nil, owned: nil, isMine: false, onThisPhone: false) == 0)
        #expect(EditorModel.getCost(price: 200, owned: true, isMine: false, onThisPhone: false) == 0)
        #expect(EditorModel.getCost(price: 200, owned: false, isMine: true, onThisPhone: false) == 0)
        #expect(EditorModel.getCost(price: 200, owned: false, isMine: false, onThisPhone: true) == 0)
    }

    @Test func theButtonSaysThePrice() {
        #expect(MarketGet.label(got: false, cost: 200) == "Get · 200 points")
        #expect(MarketGet.label(got: false, cost: 0) == "Get")
        #expect(MarketGet.label(got: true, cost: 0) == "Use")
        #expect(MarketGet.question("U_MO_C · Busan", cost: 200) == "Get U_MO_C · Busan for 200 points?")
    }

    @Test func aPriceAndOwnershipComeFromTheServerAndAreOptional() throws {
        let card = #"{"id":"a","name":"Busan","displayName":"X · Busan","city":"Busan","cityId":1,"cityCountry":"KR","official":false,"creator":{"id":"c","nickname":"X","country":"KR"},"baseId":null,"likes":0,"uses":0,"createdAt":0,"photos":{"after":"/a","before":"/b"}}"#
        let old = try JSONDecoder().decode(MarketClient.Filter.self, from: Data(card.utf8))
        #expect(old.price == nil && old.owned == nil)
        let priced = card.replacingOccurrences(of: #""createdAt":0"#, with: #""createdAt":0,"price":200,"owned":true"#)
        let new = try JSONDecoder().decode(MarketClient.Filter.self, from: Data(priced.utf8))
        #expect(new.price == 200 && new.owned == true)
    }

    @Test func purchasesAndSalesReadPlainly() {
        let sale = MarketClient.PointsEntry(kind: "sale", points: 100, at: 0, availableAt: 0, look: nil, name: "Busan")
        let bought = MarketClient.PointsEntry(kind: "purchase", points: -200, at: 0, availableAt: 0, look: nil, name: "Busan")
        #expect(PointsHistory.title(sale) { _ in nil } == "Someone got your Busan")
        #expect(PointsHistory.title(bought) { _ in nil } == "Got Busan from the market")
    }
}
