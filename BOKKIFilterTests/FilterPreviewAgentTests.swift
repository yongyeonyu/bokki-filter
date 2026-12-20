import AVFoundation
import BOKKIBYOA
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
}
