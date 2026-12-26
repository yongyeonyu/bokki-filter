import AVFoundation
import BOKKIBYOA
#if os(iOS)
import DeviceCheck
#endif
import Foundation
import Testing
@testable import BOKKIFilter

struct FilterPreviewAgentTests {
    private func status(_ proposal: AgentProposal, phase: String = "accepted") throws -> AgentStatus {
        let encoded = try JSONEncoder().encode(proposal)
        let record: [String: Any] = ["proposal": try JSONSerialization.jsonObject(with: encoded),
                                     "phase": phase, "progress": 0]
        return try JSONDecoder().decode(AgentStatus.self, from: JSONSerialization.data(withJSONObject: record))
    }

    @Test func revisionIsLocalAndStable() throws {
        var offer = FilterPreviewAgent.Offer()
        offer.update("local-private-test-path|Seoul|8")
        let first = try #require(offer.proposal)
        let text = String(decoding: try JSONEncoder().encode(first), as: UTF8.self)
        #expect(!text.contains("local-private-test-path"))
        #expect(!text.contains("Seoul"))
        #expect(first.tool == "preview_look")
        offer.update("local-private-test-path|Seoul|8")
        #expect(first == offer.proposal)
        let accepted = try status(first)
        #expect(offer.permits(accepted))
        offer.update("local-private-test-path|Seoul|9")
        #expect(!offer.permits(accepted))
        let changed = try #require(offer.proposal)
        #expect(first.conversation == changed.conversation)
        #expect(first.command != changed.command)
        offer.update(nil)
        #expect(offer.proposal == nil)
        offer.update("local-private-test-path|Seoul|8")
        #expect(!offer.permits(accepted))
    }

    @Test func onlyCurrentPreviewCanAdvance() throws {
        var offer = FilterPreviewAgent.Offer()
        offer.update("sample")
        let p = try #require(offer.proposal)
        for phase in ["pending", "running", "completed", "rejected", "failed", "cancelled"] {
            let job = try status(p, phase: phase)
            #expect(!offer.permits(job))
        }
        let other = AgentProposal(conversation: p.conversation, command: p.command,
                                  target: p.target, options: p.options, revision: p.revision, tool: "request_save")
        let save = try status(other)
        #expect(!offer.permits(save))
    }

    private actor FakeHub: FilterPreviewAgent.Service {
        var choices: [AgentProposal] = []
        var readyCount = 0
        var publishCount = 0
        var jobs: [AgentStatus] = []
        func publish(_ offers: [AgentProposal]) { choices = offers; publishCount += 1 }
        func inbox() -> [AgentStatus] { jobs }
        func ready(_ job: AgentStatus) { readyCount += 1 }
        func enqueue(_ job: AgentStatus) { jobs = [job, job] }
    }

    @Test func publishAndCheckBeforeAcknowledging() async throws {
        let service = FakeHub()
        let agent = FilterPreviewAgent(testService: service)
        try await agent.refresh(renderedKey: "sample")
        let choices = await service.choices
        let first = try #require(choices.first)
        await service.enqueue(try status(first))
        try await agent.refresh(renderedKey: "sample")
        #expect(await service.readyCount == 1)
        try await agent.refresh(renderedKey: "sample")
        #expect(await service.readyCount == 1)
        try await agent.refresh(renderedKey: "changed")
        #expect(await service.readyCount == 1)
        try await agent.refresh(renderedKey: nil)
        #expect(await service.choices.isEmpty)
    }

    @Test func latePreviewRequestIsReceivedWithoutRepublishingOrChangingEdit() async throws {
        let service = FakeHub()
        let agent = FilterPreviewAgent(testService: service)
        try await agent.refresh(renderedKey: "sample")
        let choices = await service.choices
        let first = try #require(choices.first)
        #expect(try await agent.receive(renderedKey: "sample") == false)
        await service.enqueue(try status(first))
        #expect(try await agent.receive(renderedKey: "different edit") == false)
        #expect(await service.readyCount == 0)
        #expect(try await agent.receive(renderedKey: "sample"))
        #expect(try await agent.receive(renderedKey: "sample"))
        #expect(await service.readyCount == 1)
        #expect(await service.publishCount == 1)
        try await agent.refresh(renderedKey: "different edit")
        #expect(try await agent.receive(renderedKey: "sample") == false)
        #expect(try await agent.receive(renderedKey: "different edit") == false)
        #expect(await service.readyCount == 1)
    }

    @Test func deviceConnectionNeedsConsent() async throws {
        let host = try #require(AgentConnection(host: "filter.invalid"))
        do {
            _ = try await BYOAHub.deviceTicket(to: host, product: "filter",
                keyID: Data(repeating: 0, count: 32).base64EncodedString(), authorize: { false })
            Issue.record("A declined connection must not issue a ticket")
        } catch let failure as BYOAHub.Failure {
            #expect(failure == .declined || failure == .blocked)
            print(failure == .declined ? "Filter device consent declined" : "Filter device proof unavailable")
        }
    }

    @Test func deviceRegistrationUsesOnlyConfiguredProductionProduct() {
        #expect(FilterDeviceIdentityStore.configuration(host: nil, bundleID: "com.bokki.filter") == nil)
        #expect(FilterDeviceIdentityStore.configuration(host: "https://example.invalid", bundleID: "com.bokki.filter") == nil)
        #expect(FilterDeviceIdentityStore.configuration(host: "example.invalid", bundleID: "com.bokki.filter.lab1219") == nil)
        #expect(FilterDeviceIdentityStore.configuration(host: "example.invalid", bundleID: "com.bokki.filter")?.connection.host == "example.invalid")
    }

    @Test func registrationDoesNotStartWithoutConsent() async throws {
        let agent = FilterPreviewAgent()
        do {
            _ = try await agent.connect(approved: false)
            Issue.record("A declined connection must not start")
        } catch let failure as BYOAHub.Failure {
            #expect(failure == .declined)
        }
    }

    @Test func noIssuerStaysOffline() async throws {
        let agent = FilterPreviewAgent()
        let session = try await agent.managementHub()
        #expect(session == nil)
        try await agent.refresh(renderedKey: "sample")
        try await agent.refresh(renderedKey: nil)
    }

    @MainActor @Test func isolatedPhotoReview() async throws {
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks()
        let data = try PhotoFixture.make(.init(type: .jpeg))
        model.photo = try #require(await model.engine.load(data))
        let key = model.renderKey
        let proposal = try #require(await model.localSuggestion())
        #expect(model.renderKey == key)
        model.strength = 3
        #expect(!model.approveSuggestion(proposal))
        let next = try #require(await model.localSuggestion())
        #expect(model.approveSuggestion(next))
        #expect(model.selected == next.id && model.strength == next.level)
        #expect(!model.exporting)
    }

    @Test func reviewTimeStaysInsideTrim() {
        let start = CMTime(value: 1, timescale: 2)
        for time in [CMTime.invalid, .indefinite, .zero, CMTime(value: 2, timescale: 1), CMTime(value: 3, timescale: 1)] {
            #expect(EditorModel.reviewTime(time, start: start, end: 2) == start)
        }
        let middle = CMTime(value: 1, timescale: 1)
        #expect(EditorModel.reviewTime(middle, start: start, end: 2) == middle)
    }

    @MainActor @Test func isolatedMovieReview() async throws {
        let model = EditorModel()
        model.looks = FilterEngine.loadLooks()
        let url = try await TestClip.make()
        defer { ExportFiles.discard(url) }
        _ = await model.open(video: url)
        defer { model.closeVideo() }
        model.player?.pause()
        await model.player?.seek(to: CMTime(value: 2, timescale: 1), toleranceBefore: .zero, toleranceAfter: .zero)
        let key = model.renderKey
        let proposal = try #require(await model.localSuggestion())
        #expect(model.renderKey == key)
        #expect(model.approveSuggestion(proposal))
        #expect(model.selected == proposal.id && !model.exporting)
    }

    private final class FakeDeviceStore: FilterDeviceEnrolling, @unchecked Sendable {
        let connection: AgentConnection
        var storedRecord: FilterDeviceIdentityStore.Record?
        var storedHub: BYOAHub?
        var generatedKeys = 0
        var forgottenIdentities: [UUID] = []
        var forgottenSessions: [UUID] = []
        var ticketResults: [Result<String, Error>] = []
        var validateResults: [Result<Void, Error>] = []

        init(host: String = "example.invalid") throws {
            connection = try #require(AgentConnection(host: host))
        }

        func makeHub() throws -> BYOAHub {
            let json = #"{"token":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","host":"\#(connection.host)","expires":4102444800}"#
            let session = try JSONDecoder().decode(BYOAHub.Session.self, from: Data(json.utf8))
            return try BYOAHub(connection: connection, session: session)
        }

        func identity() async throws -> FilterDeviceIdentityStore.Record {
            if let storedRecord { return storedRecord }
            generatedKeys += 1
            let key = Data(repeating: UInt8(generatedKeys), count: 32).base64EncodedString()
            let record = FilterDeviceIdentityStore.Record(account: UUID(), keyID: key)
            storedRecord = record
            return record
        }

        func session() throws -> BYOAHub? { storedHub }
        func saveSession(_ hub: BYOAHub, account: UUID) throws { storedHub = hub }
        func forgetSession(account: UUID) throws {
            forgottenSessions.append(account)
            storedHub = nil
        }
        func forgetIdentity(account: UUID) throws {
            forgottenIdentities.append(account)
            storedHub = nil
            if storedRecord?.account == account { storedRecord = nil }
        }
        func issueTicket(keyID: String) async throws -> String {
            guard !ticketResults.isEmpty else { return "ticket-" + keyID }
            return try ticketResults.removeFirst().get()
        }
        func connectHub(ticket: String) async throws -> BYOAHub { try makeHub() }
        func validateSession(_ hub: BYOAHub) async throws {
            guard !validateResults.isEmpty else { return }
            try validateResults.removeFirst().get()
        }
    }

    @Test func deviceKeyRotationClassificationAndMessages() {
        #expect(FilterPreviewAgent.shouldRotateDeviceKey(BYOAHub.Failure.server(401)))
        #expect(!FilterPreviewAgent.shouldRotateDeviceKey(BYOAHub.Failure.server(503)))
        #expect(!FilterPreviewAgent.shouldRotateDeviceKey(URLError(.notConnectedToInternet)))
        #if os(iOS)
        let invalidKey = NSError(domain: DCErrorDomain, code: DCError.invalidKey.rawValue)
        let unavailable = NSError(domain: DCErrorDomain, code: DCError.serverUnavailable.rawValue)
        #expect(FilterPreviewAgent.shouldRotateDeviceKey(invalidKey))
        #expect(!FilterPreviewAgent.shouldRotateDeviceKey(unavailable))
        #expect(AgentReviewView.connectionFailureMessage(for: invalidKey).contains("App Attest"))
        #endif
        #expect(AgentReviewView.connectionFailureMessage(for: BYOAHub.Failure.server(401)).contains("TestFlight"))
        #expect(AgentReviewView.connectionFailureMessage(for: URLError(.timedOut)).contains("internet"))
    }

    @Test func staleDevelopmentDeviceKeyRotatesOnceAndConnects() async throws {
        let store = try FakeDeviceStore()
        let staleAccount = UUID()
        store.storedRecord = .init(account: staleAccount, keyID: Data(repeating: 9, count: 32).base64EncodedString())
        store.ticketResults = [.failure(BYOAHub.Failure.server(401)), .success("fresh-ticket")]
        let agent = FilterPreviewAgent(testDevice: store)

        let hub = try await agent.connect(approved: true)
        #expect(hub.connection.host == "example.invalid")
        #expect(store.forgottenIdentities == [staleAccount])
        #expect(store.generatedKeys == 1)
        #expect(store.storedRecord?.account != staleAccount)
        #expect(store.storedHub != nil)
    }

    @Test func unestablishedKeyIsCleanedUpWhenInitialAttestationFails() async throws {
        let store = try FakeDeviceStore()
        store.ticketResults = [.failure(URLError(.networkConnectionLost))]
        let agent = FilterPreviewAgent(testDevice: store)

        await #expect(throws: URLError.self) {
            _ = try await agent.connect(approved: true)
        }
        #expect(store.storedRecord == nil)
        #expect(store.forgottenIdentities.count == 1)
    }

    @Test func revokedSessionIsClearedByValidatedManagementHub() async throws {
        let store = try FakeDeviceStore()
        let record = try await store.identity()
        store.storedHub = try store.makeHub()
        store.validateResults = [.failure(BYOAHub.Failure.server(401))]
        let agent = FilterPreviewAgent(testDevice: store)

        let validated = try await agent.validatedManagementHub()
        #expect(validated == nil)
        #expect(store.storedHub == nil)
        #expect(store.forgottenSessions == [record.account])
    }

    @Test func foregroundResumeKeepsSameCommandUntilRenewalWindow() async throws {
        final class ClockBox: @unchecked Sendable { var current = ContinuousClock.now }
        let box = ClockBox()
        let service = FakeHub()
        let agent = FilterPreviewAgent(testService: service, now: { box.current })

        try await agent.refresh(renderedKey: "photo|Seoul|6")
        let first = try #require(await service.choices.first)
        #expect(await service.publishCount == 1)

        // Returning from BOKKI BYOA / AI assistant with the same edit keeps the exact command UUID
        // and does not republish before the 240s renewal threshold, while still checking inbox.
        box.current = box.current.advanced(by: .seconds(45))
        await service.enqueue(try status(first))
        try await agent.refresh(renderedKey: "photo|Seoul|6")
        #expect(await service.publishCount == 1)
        #expect(await service.readyCount == 1)
        #expect(try await agent.receive(renderedKey: "photo|Seoul|6"))

        // After 240s, the same command UUID is renewed on the server without rotating it.
        box.current = box.current.advanced(by: .seconds(245))
        try await agent.refresh(renderedKey: "photo|Seoul|6")
        #expect(await service.publishCount == 2)
        #expect(await service.choices.first == first)
    }
}
