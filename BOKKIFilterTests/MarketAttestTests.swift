import DeviceCheck
import Foundation
import Testing
@testable import BOKKIFilter

/// In the same serialized suite as the other market tests: they share the stub server's tables.
extension MarketClientTests {
    private static let token = String(repeating: "cd", count: 32)
    private static let filter = "0123456789abcdef01234567"

    private func attesting(_ attestor: AttestorStub, limit: TimeInterval = MarketAttest.timeLimit,
                           clock: ClockStub = ClockStub()) -> (MarketClient, MarketKeychain, MarketAttest.Store) {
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
                                  keychain: keychain, attestor: attestor, attestLimit: limit, clock: { clock.now })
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

    @Test func aSignedRequestCarriesTheServersTimeNotAWrongDeviceClock() async throws {
        let attestor = AttestorStub()
        // The device thinks it is 1970-01-12; the server's answers say 2026-11-29 05:12:00 GMT.
        let (client, keychain, store) = attesting(attestor)
        defer { clean(keychain, store); MarketStub.date = nil }
        MarketStub.date = "Sun, 29 Nov 2026 05:12:00 GMT"
        try await client.ensureAccount(country: "KR", nickname: nil)
        _ = try await client.like(Self.filter, true)
        let time = try #require(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Time").flatMap { Int($0) })
        let server = try #require(MarketClient.serverTime("Sun, 29 Nov 2026 05:12:00 GMT"))
        #expect(abs(time - Int(server.timeIntervalSince1970)) <= 1, "signed at the server's time, within the 5-minute window")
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
            let clock = ClockStub()
            let (client, keychain, store) = attesting(attestor, clock: clock)
            defer { clean(keychain, store) }
            try await client.ensureAccount(country: "KR", nickname: nil)
            #expect(keychain.token() == Self.token, "the account is made either way")
            #expect((store.load() != nil) == kept)
            attestor.attestError = nil
            clock.pass(MarketAttest.retryAfter)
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

    @Test func anOfferThatGotNoAnswerIsMadeAgain() async throws {
        // -1: cancelled, tried again at once. 500: failed, tried again after the wait.
        for (status, wait) in [(-1, 0), (500, MarketAttest.retryAfter)] {
            let attestor = AttestorStub()
            let clock = ClockStub()
            let (client, keychain, store) = attesting(attestor, clock: clock)
            defer { clean(keychain, store) }
            keychain.save(Self.token)
            MarketStub.routes["POST /v1/me/attest"] = (status, #"{"error":"server","message":"Something went wrong. Try again."}"#)
            #expect(try await client.like(Self.filter, true) == 1, "the like goes without proof")
            #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Key") == nil)
            MarketStub.routes["POST /v1/me/attest"] = (200, #"{"attested":true}"#)
            clock.pass(wait)
            _ = try await client.like(Self.filter, true)
            #expect(paths().filter { $0 == "POST /v1/me/attest" }.count == 2)
            #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Key") == "key2")
        }
    }

    @Test func aRefusedOfferIsNotMadeAgain() async throws {
        let attestor = AttestorStub()
        let clock = ClockStub()
        let (client, keychain, store) = attesting(attestor, clock: clock)
        defer { clean(keychain, store) }
        keychain.save(Self.token)
        MarketStub.routes["POST /v1/me/attest"] = (200, #"{"attested":false}"#)
        _ = try await client.like(Self.filter, true)
        clock.pass(MarketAttest.retryAfter)
        _ = try await client.like(Self.filter, true)
        #expect(paths().filter { $0 == "POST /v1/me/attest" }.count == 1)
    }

    @Test func aDroppedKeyIsOfferedAnew() async throws {
        let attestor = AttestorStub()
        let clock = ClockStub()
        let (client, keychain, store) = attesting(attestor, clock: clock)
        defer { clean(keychain, store) }
        keychain.save(Self.token)
        let like = "PUT /v1/filters/\(Self.filter)/like"
        MarketStub.routes[like] = (200, #"{"liked":true,"likes":1,"rekey":true}"#)
        _ = try await client.like(Self.filter, true)
        MarketStub.routes[like] = (200, #"{"liked":true,"likes":1}"#)
        attestor.assertionError = DCError(.invalidKey)
        _ = try await client.like(Self.filter, true)
        #expect(store.load() == nil)
        attestor.assertionError = nil
        clock.pass(MarketAttest.retryAfter)
        _ = try await client.like(Self.filter, true)
        #expect(paths().filter { $0 == "POST /v1/me/attest" }.count == 3)
        #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Key") == "key3")
    }

    @Test func aSlowAppleHoldsNothingUpAndIsLeftAloneForAWhile() async throws {
        let attestor = AttestorStub()
        attestor.attestDelay = 3
        let clock = ClockStub()
        let (client, keychain, store) = attesting(attestor, limit: 0.5, clock: clock)
        defer { clean(keychain, store) }
        let start = ContinuousClock.now
        try await client.ensureAccount(country: "KR", nickname: nil)
        _ = try await client.like(Self.filter, true)
        #expect(ContinuousClock.now - start < .seconds(2.5), "neither waited for Apple")
        #expect(keychain.token() == Self.token)
        #expect(paths() == ["POST /v1/attest/challenge", "POST /v1/accounts", "PUT /v1/filters/\(Self.filter)/like"])
        #expect(attestor.made == 1, "no second try so soon")
        // The late answer changes nothing.
        try await Task.sleep(for: .seconds(3))
        #expect(store.load() == nil && !paths().contains("POST /v1/me/attest"))
        attestor.attestDelay = 0
        clock.pass(MarketAttest.retryAfter)
        _ = try await client.like(Self.filter, true)
        #expect(MarketStub.sent.last?.value(forHTTPHeaderField: "X-Bokki-Key") == "key2")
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

/// The client's clock, moved by hand.
final class ClockStub: @unchecked Sendable {
    private(set) var now = Date(timeIntervalSince1970: 1_000_000)
    func pass(_ seconds: TimeInterval) { now += seconds }
}

struct MarketAttestTimingTests {
    @Test func aFailureIsLeftAloneForAFewMinutes() {
        let failed = Date(timeIntervalSince1970: 1_000_000)
        func backs(_ after: TimeInterval) -> Bool { MarketAttest.backsOff(failedAt: failed, now: failed + after) }
        #expect(!MarketAttest.backsOff(failedAt: nil, now: failed))
        #expect(backs(0) && backs(MarketAttest.retryAfter - 1))
        #expect(!backs(MarketAttest.retryAfter))
        #expect(!backs(-60), "a clock set back does not extend the wait")
    }

    @Test func workInTimeAnswersAndSlowWorkIsGivenUp() async throws {
        #expect(try await MarketAttest.within(5) { 7 } == 7)
        await #expect(throws: DCError.self) { try await MarketAttest.within(5) { () -> Int in throw DCError(.invalidKey) } }
        await #expect(throws: MarketAttest.TimedOut.self) {
            try await MarketAttest.within(0.05) { try await Task.sleep(for: .seconds(30)) }
        }
    }

    @Test func aCancelledCallerStopsWaiting() async {
        let waiting = Task { try await MarketAttest.within(30) { try await Task.sleep(for: .seconds(30)) } }
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
    }
}

struct MarketAttestTextTests {
    /// The same line as in server/test/attest.test.js: the two sides must build one text.
    @Test func theSignedTextIsTheServers() {
        let text = MarketAttest.signedText(method: "PUT", path: "/v1/filters/ab/like", body: Data(), token: "t", time: 5)
        #expect(text == "PUT\n/v1/filters/ab/like\ne3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\ne3b98a4da31a127d4bde6e43033f66ba274cab0eb7eb1c70ec41402bf6273dd8\n5")
    }
}

struct MarketClockTests {
    @Test func theServersDateHeaderIsReadAndOnlyThat() {
        let date = MarketClient.serverTime("Sun, 29 Nov 2026 05:12:00 GMT")
        #expect(date?.timeIntervalSince1970 == 1_795_929_120)
        #expect(MarketClient.serverTime("29/11/2026") == nil && MarketClient.serverTime("") == nil)
    }

    @Test func theSigningTimeIsTheDeviceClockMovedByTheOffset() {
        let device = Date(timeIntervalSince1970: 1_000)
        #expect(MarketClient.signingTime(device: device, offset: 0) == 1_000)
        #expect(MarketClient.signingTime(device: device, offset: 3_600.4) == 4_600)
        #expect(MarketClient.signingTime(device: device, offset: .nan) == 1_000)
    }
}
