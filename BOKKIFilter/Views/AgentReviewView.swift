import SwiftUI
import AVFoundation
import BOKKIBYOA
#if os(iOS)
import DeviceCheck
#endif

extension EditorModel {
    struct LocalSuggestion {
        let revision: String
        let id: String
        let title: String
        let reason: String
        let level: Double
        let image: UIImage
    }

    var suggestionKey: String? {
        guard photo != nil, batch.count <= 1, !exporting, !isOpeningItem, !restoringEdit,
              !applyingProject, !dragging, !convertsLog, detectedLog == nil, lookSlate == nil,
              activeCutout == nil, decorForSave == nil, shownPoster == nil, !showsDecor else { return nil }
        return renderKey + "|\(store.hasPro)|\(openingSerial)|\(movieTrim?.start ?? -1)|\(movieTrim?.end ?? -1)"
    }

    nonisolated static func reviewTime(_ current: CMTime, start: CMTime, end: Double) -> CMTime {
        current.isNumeric && current >= start && current.seconds < end ? current : start
    }

    nonisolated static func suggestionOrder(_ m: CustomRecipe.Measure) -> [(String, String)] {
        var picks: [(String, String)] = []
        if m.middle < 0.28 { picks.append(("tokyo_street", "Night tones for a low-light scene.")) }
        if m.middle > 0.72 && m.colour < 0.2 { picks.append(("otaru_snow", "Subtle detail for bright, neutral tones.")) }
        if m.mean.z > m.mean.x + 0.04 { picks.append(("golden_years_film", "Warm film tones for a cool scene.")) }
        if m.mean.x > m.mean.z + 0.08 { picks.append(("jeonju_table", "Soft contrast for warm colours.")) }
        picks.append(("summer_platform", "A natural finish for balanced light."))
        return picks
    }

    func localSuggestion() async -> LocalSuggestion? {
        guard let revision = suggestionKey, let photo, let tones = await engine.tones(of: photo),
              !Task.isCancelled, revision == suggestionKey else { return nil }
        let available = looks.filter { $0.cube != nil && (video == nil || !$0.isPhotoOnly) && (store.hasPro || !ProLooks.isPro($0)) }
        for (city, reason) in Self.suggestionOrder(tones) {
            guard let look = available.first(where: { $0.id == "shotguide-" + city }) else { continue }
            let level = tones.light - tones.dark > 0.85 ? 4.0 : 6.0
            let amount = Self.intensity(forStrength: level)
            let image: UIImage?
            if let video {
                let start = firstFrame
                let time = Self.reviewTime(player?.currentTime() ?? start, start: start,
                                           end: movieTrim?.end ?? movieDesk.duration)
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
                generator.maximumSize = CGSize(width: 1200, height: 1200)
                generator.videoComposition = try? await VideoFilter.previewComposition(video, look: look,
                    intensity: amount, usesFaces: usesFaces, preCorrection: correction, match: matchAdjustment,
                    blur: videoBlur, picture: videoPicture, framing: shownVideoGeometry)
                guard generator.videoComposition != nil, !Task.isCancelled, revision == suggestionKey else { return nil }
                generator.requestedTimeToleranceBefore = .zero
                var picture = try? await generator.image(at: time)
                if picture == nil, time != start, !Task.isCancelled, revision == suggestionKey {
                    picture = try? await generator.image(at: start)
                }
                guard let frame = picture else { return nil }
                image = UIImage(cgImage: frame.image)
            } else {
                image = await engine.preview(photo, look: look, intensity: amount, usesFaces: usesFaces,
                                             preCorrection: previewCorrection, light: previewLight)
            }
            guard let image, !Task.isCancelled, revision == suggestionKey else { return nil }
            return LocalSuggestion(revision: revision, id: look.id, title: look.name, reason: reason, level: level, image: image)
        }
        return nil
    }

    func approveSuggestion(_ suggestion: LocalSuggestion) -> Bool {
        guard suggestionKey == suggestion.revision, let look = looks.first(where: { $0.id == suggestion.id }),
              OsmoSlate.adaptiveCities.contains(look.id), look.cube != nil, (video == nil || !look.isPhotoOnly),
              store.hasPro || !ProLooks.isPro(look), [4.0, 6.0].contains(suggestion.level) else { return false }
        restoringEdit = true
        defer { restoringEdit = false }
        group = nil
        selected = look.id
        strength = suggestion.level
        return true
    }
}

struct AgentReviewView: View {
    let model: EditorModel
    @State private var suggestion: EditorModel.LocalSuggestion?
    @Environment(\.scenePhase) private var phase
    @State private var hub: BYOAHub?
    @State private var connectionNotice: String?
    @State private var canConnect = false
    @State private var confirmConnection = false
    @State private var connectionRequest: UUID?
    @State private var connecting = false
    @State private var receivedAgentKey: String?
    @State private var receivedCommand: UUID?
    @State private var sendingDecision = false
    @State private var decisionNotice: String?
    @State private var trialNotice: String?
    @State private var agentPreviewStatus: String?
    @State private var loading = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    nonisolated static func connectionFailureMessage(for error: Error) -> String {
        if let failure = error as? BYOAHub.Failure {
            switch failure {
            case .server(401):
                return "Device verification was rejected. Install BOKKI Filter from TestFlight or the App Store to connect BOKKI BYOA."
            case .server(403), .blocked:
                return "BOKKI BYOA connection is temporarily unavailable. Try again in a moment."
            case .expired:
                return "App authorization expired. Tap Connect this app to reconnect."
            case .declined:
                return "Connection was cancelled."
            case .invalidResponse, .server:
                return "Connection status unavailable. Try again."
            }
        }
        if error is URLError {
            return "Could not reach BOKKI BYOA. Check your internet connection and try again."
        }
        #if os(iOS)
        let nsError = error as NSError
        if nsError.domain == DCErrorDomain {
            return "App Attest could not verify this device. Check your internet connection or use a TestFlight or App Store build."
        }
        #endif
        return "Connection status unavailable. Try again."
    }

    private func decide(_ approved: Bool, key: String, command: UUID) {
        guard !sendingDecision, phase == .active, livePreviewKey == key, receivedCommand == command else { return }
        sendingDecision = true
        decisionNotice = nil
        Task {
            defer { sendingDecision = false }
            do {
                try await model.previewAgent.decide(renderedKey: key, command: command, approve: approved)
                guard livePreviewKey == key, receivedCommand == command else { return }
                receivedCommand = nil
                receivedAgentKey = nil
                agentPreviewStatus = approved ? "Preview approved. No photo sent." : "Preview declined."
            } catch {
                guard livePreviewKey == key, receivedCommand == command else { return }
                decisionNotice = "Reply not confirmed. Reopen AI Agents to check the request."
            }
        }
    }

    private var livePreviewKey: String? {
        hub != nil && phase != .background ? model.readyAgentKey : nil
    }

    var body: some View {
        Form {
            if let receivedAgentKey, let receivedCommand, receivedAgentKey == livePreviewKey, let image = model.graded {
                Section("AI preview") {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260)
                        .frame(maxWidth: .infinity).accessibilityLabel("AI requested look preview")
                    Text("AI preview request received").font(.headline)
                    Text("\(model.selectedLook?.name ?? "Original") · \(Int(model.strength * 10))%")
                    Text("Only your decision is sent. Your photo and edit stay on this device.")
                    if let decisionNotice { Text(decisionNotice) }
                    Button("Approve preview") { decide(true, key: receivedAgentKey, command: receivedCommand) }
                        .buttonStyle(.borderedProminent).disabled(sendingDecision)
                        .accessibilityIdentifier("bokki.filter.agent.approvePreview")
                    Button("Decline", role: .destructive) { decide(false, key: receivedAgentKey, command: receivedCommand) }
                        .buttonStyle(.bordered).disabled(sendingDecision)
                        .accessibilityIdentifier("bokki.filter.agent.declinePreview")
                }
            } else if let agentPreviewStatus {
                Section("AI preview") { Text(agentPreviewStatus).foregroundStyle(.secondary) }
            }
            Section {
                if let pick = suggestion, pick.revision == model.suggestionKey {
                    Image(uiImage: pick.image).resizable().scaledToFit().frame(maxHeight: 260)
                        .frame(maxWidth: .infinity).accessibilityLabel("Suggested look preview")
                    Text("\(pick.title) · \(Int(pick.level * 10))%").font(.headline)
                    Text(pick.reason)
                    Button("Apply to edit") {
                        if model.approveSuggestion(pick) { model.showsOptions = false }
                        else { failed = true; suggestion = nil }
                    }.accessibilityIdentifier("bokki.filter.agent.apply")
                } else if loading {
                    ProgressView("Preparing preview")
                } else {
                    Text(failed ? "Preview unavailable. Reopen AI Agents to retry." : "Open one photo or a standard video without layers or a QR look to preview a suggestion.")
                }
                Button("Cancel") { dismiss() }.accessibilityIdentifier("bokki.filter.agent.cancel")
            } header: { Text("On-device preview") } footer: {
                Text("Applying changes the edit only. Use Save in the editor to choose where to export.")
            }
            BYOAAppSettings(product: "filter", hub: hub) {
                if let trialNotice { Text(trialNotice).font(.footnote) }
                if let connectionNotice {
                    Text(connectionNotice).foregroundStyle(.orange)
                }
                if canConnect {
                    Text(hub == nil
                         ? "Step 1: Tap Connect this app below. Step 2: Tap Let BYOA manage AI connections above, copy the code, and tap Paste in BOKKI BYOA."
                         : "Tap Let BYOA manage AI connections above to copy a 2-minute registration code, then tap Paste in BOKKI BYOA.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button(hub == nil ? "Connect this app" : "Reconnect this app") { confirmConnection = true }
                        .disabled(connecting)
                    if connecting { ProgressView("Connecting…") }
                } else {
                    Text("Server connection is enabled in TestFlight and App Store builds.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Feature", value: "Look suggestions")
                LabeledContent("Processing", value: "On this device")
                LabeledContent("Apply", value: "After your review")
                LabeledContent("Save", value: "Manual only")
                Text("Connections do not approve edits. Photos and videos stay on this device.")
                    .foregroundStyle(.secondary)
            }
            .environment(\.locale, Locale(identifier: "en"))
        }
        .task(id: phase) {
            guard phase == .active else {
                if phase == .background {
                    connecting = false
                }
                return
            }
            connectionNotice = nil
            canConnect = await model.previewAgent.canConnect
            do {
                let session = try await model.previewAgent.validatedManagementHub()
                guard !Task.isCancelled else { return }
                trialNotice = await model.previewAgent.trialNotice
                hub = session
            } catch {
                guard !Task.isCancelled else { return }
                hub = try? await model.previewAgent.managementHub()
                connectionNotice = Self.connectionFailureMessage(for: error)
            }
            if let key = livePreviewKey, receivedAgentKey != key,
               (try? await model.previewAgent.receive(renderedKey: key)) == true,
               !Task.isCancelled, key == livePreviewKey {
                guard let command = await model.previewAgent.pendingCommand(for: key), key == livePreviewKey, !Task.isCancelled else { return }
                receivedCommand = command
                receivedAgentKey = key
                agentPreviewStatus = nil
            }
        }
        .confirmationDialog("Connect Filter to BOKKI BYOA?", isPresented: $confirmConnection, titleVisibility: .visible) {
            Button("Connect this app") { connectionRequest = UUID() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This registers this installation for look previews. Manage AI permissions in BOKKI BYOA. Edits still require your approval.")
        }
        .task(id: connectionRequest) {
            guard connectionRequest != nil, phase != .background else { return }
            connecting = true
            connectionNotice = nil
            defer { if !Task.isCancelled { connecting = false } }
            do {
                let connected = try await model.previewAgent.connect(approved: true)
                guard !Task.isCancelled else { return }
                hub = connected
                trialNotice = await model.previewAgent.trialNotice
                try await model.previewAgent.refresh(renderedKey: model.readyAgentKey)
            } catch {
                if !Task.isCancelled {
                    connectionNotice = Self.connectionFailureMessage(for: error)
                }
            }
        }
        .navigationTitle("AI Agents")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: livePreviewKey) {
            receivedAgentKey = nil
            receivedCommand = nil
            decisionNotice = nil
            agentPreviewStatus = nil
            guard let key = livePreviewKey else { return }
            agentPreviewStatus = "Waiting for an AI preview request…"
            do {
                try await model.previewAgent.refresh(renderedKey: key)
                if try await model.previewAgent.receive(renderedKey: key) {
                    guard key == livePreviewKey, !Task.isCancelled else { return }
                    guard let command = await model.previewAgent.pendingCommand(for: key), key == livePreviewKey, !Task.isCancelled else { return }
                    receivedCommand = command
                    receivedAgentKey = key
                    agentPreviewStatus = nil
                    return
                }
                for _ in 0..<12 {
                    try await Task.sleep(for: .seconds(5))
                    guard key == livePreviewKey, !Task.isCancelled else { return }
                    if try await model.previewAgent.receive(renderedKey: key) {
                        guard key == livePreviewKey, !Task.isCancelled else { return }
                        guard let command = await model.previewAgent.pendingCommand(for: key), key == livePreviewKey, !Task.isCancelled else { return }
                        receivedCommand = command
                        receivedAgentKey = key
                        agentPreviewStatus = nil
                        return
                    }
                }
                agentPreviewStatus = "No AI preview request received. Reopen AI Agents to check again."
            } catch {
                if !Task.isCancelled { agentPreviewStatus = "Could not check AI preview requests. Reopen AI Agents to retry." }
            }
        }
        .task(id: model.suggestionKey) {
            suggestion = nil
            failed = false
            loading = model.suggestionKey != nil
            guard loading else { return }
            let result = await model.localSuggestion()
            guard !Task.isCancelled else { return }
            suggestion = result
            failed = result == nil
            loading = false
        }
    }
}
