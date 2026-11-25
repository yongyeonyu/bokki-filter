import DeviceCheck
import Foundation
import Testing
@testable import BOKKIFilter

/// In the same serialized suite as the other market tests: they share the stub server's tables.
extension MarketClientTests {
    private static let token = String(repeating: "cd", count: 32)
    private static let filter = "0123456789abcdef01234567"

    private func attesting(_ attestor: AttestorStub) -> (MarketClient, MarketKeychain, MarketAttest.Store) {
        MarketStub.sent = []
        MarketStub.bodies = []
        MarketStub.routes = [
            "POST /v1/attest/challenge": (200, #"{"challenge":"abc.999.def"}"#),
            "POST /v1/accounts": (201, #"{"id":"x","token":"\#(Self.token)","nickname":"CalmOtter482","country":"KR","attested":true}"#),
            "POST /v1/me/attest": (200, #"{"attested":true}"#),
            "PUT /v1/filters/\(Self.filter)/like": (200, #"{"liked":true,"likes":1}"#),
            "DELETE /v1/filters/\(Self.filter)/like": (200, #"{"liked":false,"likes":0}"#),
        ]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MarketStub.self]
        let keychain = MarketKeychain(service: "com.bokki.filter.market.tests.\(UUID().uuidString)")
        let client = MarketClient(base: URL(string: "https://market.test")!, session: URLSession(configuration: configuration),
                                  keychain: keychain, attestor: attestor)
        return (client, keychain, MarketAttest.Store(service: keychain.service))
    }

    private func clean(_ keychain: MarketKeychain, _ store: MarketAttest.Store) {
        keychain.save(nil)
        store.save(nil)
    }

    private func paths() -> [String] { MarketStub.sent.map { "\($0.httpMethod ?? "") \($0.url?.path ?? "")" } }

    @Test func aNewAccountIsAttestedAndItsLikeIsSigned() async throws {
        let attestor = AttestorStub()
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store) }
        try await client.ensureAccount(country: "KR", nickname: nil)
        let made = try #require(MarketStub.bodies.last)
        let body = try #require(JSONSerialization.jsonObject(with: made) as? [String: Any])
        #expect((body["attest"] as? [String: String])?["keyId"] == "key1")
        _ = try await client.like(Self.filter, true)
        let like = try #require(MarketStub.sent.last)
        #expect(like.value(forHTTPHeaderField: "X-Bokki-Key") == "key1")
        let time = try #require(like.value(forHTTPHeaderField: "X-Bokki-Time").flatMap { Int($0) })
        let text = MarketAttest.signedText(method: "PUT", path: "/v1/filters/\(Self.filter)/like", body: Data(), token: Self.token, time: time)
        #expect(attestor.signedHashes == [MarketAttest.sha256(Data(text.utf8))])
        #expect(attestor.made == 1)
        _ = try await client.like(Self.filter, false)
        #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Key") == nil, "taking a like back earns nothing")
    }

    @Test func anAccountFromBeforeRegistersAKeyOnItsFirstLike() async throws {
        let attestor = AttestorStub()
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store) }
        keychain.save(Self.token)
        _ = try await client.like(Self.filter, true)
        _ = try await client.like(Self.filter, true)
        #expect(paths().filter { $0 == "POST /v1/me/attest" }.count == 1)
        #expect(attestor.made == 1 && attestor.signedHashes.count == 2)
    }

    @Test func withoutAppAttestRequestsGoAsBefore() async throws {
        let attestor = AttestorStub()
        attestor.isSupported = false
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store) }
        try await client.ensureAccount(country: "KR", nickname: nil)
        _ = try await client.like(Self.filter, true)
        #expect(paths() == ["POST /v1/accounts", "PUT /v1/filters/\(Self.filter)/like"])
    }

    @Test func anUnreachableAppleKeepsTheKeyAndAnyOtherErrorDropsIt() async throws {
        for (error, kept) in [(DCError(.serverUnavailable), true), (DCError(.invalidKey), false)] {
            let attestor = AttestorStub()
            attestor.attestError = error
            let (client, keychain, store) = attesting(attestor)
            defer { clean(keychain, store) }
            try await client.ensureAccount(country: "KR", nickname: nil)
            #expect(keychain.token() == Self.token, "the account is made either way")
            #expect((store.load() != nil) == kept)
            attestor.attestError = nil
            _ = try await client.like(Self.filter, true)
            #expect(attestor.made == (kept ? 1 : 2))
        }
    }

    @Test func aKeyTheServerNoLongerKeepsIsReplaced() async throws {
        let attestor = AttestorStub()
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store) }
        keychain.save(Self.token)
        store.save(MarketAttest.Key(id: "old", account: MarketAttest.hex(MarketAttest.sha256(Data(Self.token.utf8)))))
        MarketStub.routes["PUT /v1/filters/\(Self.filter)/like"] = (200, #"{"liked":true,"likes":1,"rekey":true}"#)
        _ = try await client.like(Self.filter, true)
        #expect(store.load() == nil)
    }

    @Test func aFailedSignatureStillSendsTheLike() async throws {
        let attestor = AttestorStub()
        attestor.assertionError = DCError(.invalidKey)
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store) }
        keychain.save(Self.token)
        let likes = try await client.like(Self.filter, true)
        #expect(likes == 1)
        #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Assertion") == nil)
        #expect(store.load() == nil)
    }
}

struct MarketAttestTextTests {
    /// The same line as in server/test/attest.test.js: the two sides must build one text.
    @Test func theSignedTextIsTheServers() {
        let text = MarketAttest.signedText(method: "PUT", path: "/v1/filters/ab/like", body: Data(), token: "t", time: 5)
        #expect(text == "PUT\n/v1/filters/ab/like\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\ne3b98a4da31a127d4bde6e43033f66ba274cab0eb7eb1c70ec41402bf6273dd8\n5")
    }
}
