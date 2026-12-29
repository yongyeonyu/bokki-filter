import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The root: owns the model, shows the editor (it is the first screen: a plus where the picture goes), and hosts the sheets and the alert.
struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = EditorModel()

    var body: some View {
        @Bindable var model = model
        ZStack {
            Color.white.ignoresSafeArea()
            Style.paper.ignoresSafeArea()
            EditorView(model: model)
                .disabled(model.restoringProjectState)
            if let progress = model.importProgress { OpeningBadge(progress: progress) }
            if let text = model.progressText, model.status == nil {
                VStack {
                    Spacer()
                    ProgressTextBadge(text: text).padding(.bottom, 120).padding(.horizontal, 20)
                }
            }
            if let status = model.status {
                VStack {
                    Spacer()
                    StatusBadge(text: status, saved: model.showsSaveCheck).padding(.bottom, 120).padding(.horizontal, 20)
                }
                .transition(.opacity)
            }
            if model.launchCover {
                // The purchase screen's own colour, so it seems to be there from the first frame.
                PurchasesView.night.ignoresSafeArea()
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.launchCover)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.status)
        // The badge goes away after a few seconds; VoiceOver hears it once when it appears.
        .onChange(of: model.store.hasPro) { model.accessLost() }
        .onChange(of: model.store.accessNotice) { _, text in
            guard let text else { return }
            model.showStatus(text, failed: true)
            model.store.accessNotice = nil
        }
        .onChange(of: model.status) { _, text in
            if let text { AccessibilityNotification.Announcement(text).post() }
        }
        .preferredColorScheme(.light)
        .modifier(EditorDrivers(model: model))
        .modifier(FilterAnalyticsScreens(model: model))
        .task {
            FilterAnalytics.appOpened()
            // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable launch points check:
            // Task { await model.checkMarketNews() }
            await model.start()
        }
        // Creator, Chart, and BYOA deep links come here (`FilterLink` market links are ignored while Market is disabled).
        .onOpenURL { model.openFilterLink($0) }
        // [MARKET_DISABLED] Uncomment to re-enable Filter Market sheet:
        /*
        .sheet(isPresented: $model.market.shows) {
            MarketView(model: model)
                .presentationSizing(.form)
        }
        */
        .onChange(of: model.pickerItems) { _, items in model.picked(items) }
        .alert("Name this project", isPresented: $model.namingProject) {
            TextField("Name", text: $model.projectName)
            Button("Save") { model.saveProject(named: model.projectName) }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $model.showsPhotoPicker, selection: $model.pickerItems, maxSelectionCount: 50,
                      matching: .any(of: [.images, .videos]), preferredItemEncoding: .current, photoLibrary: .shared())
        .onChange(of: model.shared?.id) { _, id in
            // The share sheet is a UIKit popover at the save button on an iPad.
            guard id != nil, let files = model.shared else { return }
            model.shared = nil
            Presenter.share(files.urls, anchor: Presenter.shareAnchor) { model.finishSharing() }
        }
        // Sheets: full height on a phone, a form sheet on a wide screen.
        .sheet(isPresented: $model.showsOptions) {
            ExportOptionsView(model: model)
                .presentationSizing(.form)
        }
        .sheet(isPresented: $model.showsAlbumPicker) {
            AlbumPickerView(reader: model.libraryReader) { group, items in model.openLibraryGroup(group, items: items) }
                .presentationSizing(.form)
        }
        .sheet(isPresented: $model.showsPaywall, onDismiss: model.paywallDismissed) {
            PaywallView(store: model.store, proNote: EditorModel.proPartsNote(model.paywallLeavesOut),
                        saveWithoutPro: model.paywallLeavesOut.isEmpty ? nil : { model.saveWithoutPro() })
                .presentationSizing(.form)
        }
        .sheet(isPresented: $model.showsPurchases, onDismiss: model.launchOfferClosed) {
            PurchasesView(store: model.store, hero: model.graded ?? model.original ?? model.purchasesHero)
                .presentationSizing(.form)
        }
        // [MARKET_DISABLED] Uncomment to re-enable Profile & Points sheet:
        /*
        .sheet(isPresented: $model.showsPoints) {
            PointsView(model: model)
                .presentationSizing(.form)
        }
        */
        .sheet(isPresented: $model.showsCutout) {
            CutoutSheet(model: model)
        }
        .fullScreenCover(isPresented: $model.showsCollage) {
            CollageView(model: model)
        }
        .sheet(isPresented: $model.showsRetouch) {
            RetouchSheet(model: model)
        }
        .fullScreenCover(item: $model.tuning, onDismiss: model.refreshTunedThumbnail) { look in
            // A bundled look and one from the Filter Market are never changed themselves: the first edit makes a copy.
            let bundled = model.isCopiedToEdit(look)
            LookTuning(look: look, scopes: model.scopes, ink: Style.ink, tint: Style.rose,
                       onChange: { model.recipeEdited() }, onRemove: { model.remove(look) },
                       full: model.isColorEditable(look) || bundled, measure: { await model.measureTones() },
                       onFork: bundled ? { recipe in model.forkLook(look, recipe: recipe) } : nil,
                       preview: AnyView(TuningPreview(model: model)))
        }
        .sheet(item: $model.savingAs) { look in
            CityPicker(cities: model.cityChoices(for: look)) { city in model.finishSaveAs(city: city) }
                .presentationSizing(.form)
        }
        .background { KeyboardShortcuts(model: model) }
        // Each importer sits on a view of its own: two on one view, only one of them opens.
        .background {
            Color.clear.fileImporter(isPresented: $model.importingCube, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .data]) { result in
                if case .success(let url) = result { Task { await model.importCube(url) } }
            }
        }
        .background {
            Color.clear.fileImporter(isPresented: $model.importingFiles, allowedContentTypes: [.image, .movie, CreatorProject.type, .folder], allowsMultipleSelection: true) { result in
                model.importFiles(result)
            }
        }
        .alert("Photos access", isPresented: Binding(get: { model.photosAccessMessage != nil }, set: { if !$0 { model.photosAccessMessage = nil } })) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.photosAccessMessage ?? "")
        }
        .modifier(BatchPromptAlert(model: model))
        .alert(model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// "Filter N items?" over a large batch: Start or Cancel answers the save that is waiting.
private struct BatchPromptAlert: ViewModifier {
    let model: EditorModel

    func body(content: Content) -> some View {
        content.alert(model.batchPrompt?.title ?? "", isPresented: Binding(get: { model.batchPrompt != nil }, set: { _ in })) {
            Button("Start") { model.answerBatchPrompt(start: true) }
                .accessibilityIdentifier("bokki.filter.batch.start")
            Button("Cancel", role: .cancel) { model.answerBatchPrompt(start: false) }
                .accessibilityIdentifier("bokki.filter.batch.cancel")
        } message: {
            Text(model.batchPrompt?.message ?? "")
        }
    }
}

/// What redraws the picture and the graphs: the render key (strength, look, faces, ...), the comparison and the
/// selection haptic. Read here, in a modifier of their own, so a slider tick does not rebuild `ContentView`.
private struct EditorDrivers: ViewModifier {
    let model: EditorModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            // The automatic project follows the edits once they rest, and at once when the app is left.
            .task(id: model.autosaveKey) {
                try? await Task.sleep(for: EditorModel.autosaveDelay)
                if !Task.isCancelled { model.autosaveNow() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    model.autosaveNow()
                } else if let key = model.readyAgentKey {
                    Task { try? await model.previewAgent.refresh(renderedKey: key) }
                }
            }
            .task(id: model.readyAgentKey) {
                do {
                    try await model.previewAgent.refresh(renderedKey: model.readyAgentKey)
                } catch {
                    if !Task.isCancelled { model.showStatus("Could not sync the look preview.", failed: true) }
                }
            }
            .sensoryFeedback(.selection, trigger: model.selected)
            .task(id: model.renderKey) {
                await model.renderSelected()
                await model.measureSelected()
            }
            .task(id: model.comparing) { await model.showComparison() }
    }
}

/// Keyboard shortcuts for what the buttons already do: Open (Photos) Command-O, Open from Files Shift-Command-O,
/// Save Command-S, the previous and next look with the arrow keys. Command-Comma is on the options button, and the space
/// bar (hold to compare) is on the picture. The buttons here have no label and are hidden from VoiceOver.
private struct KeyboardShortcuts: View {
    let model: EditorModel

    var body: some View {
        ZStack {
            shortcut("o", [.command], whileSaving: false) { model.showsPhotoPicker = true }
            shortcut("o", [.command, .shift], whileSaving: false) { model.importingFiles = true }
            shortcut("s", [.command], whileSaving: false) { if model.showsEditor, model.importProgress == nil { model.shareOrCancel(to: .photos) } }
            shortcut("z", [.command], whileSaving: false) {
                if !model.showsCutout, !model.showsRetouch, !model.showsDecor { model.undoEdit() }
            }
            shortcut("z", [.command, .shift], whileSaving: false) {
                if !model.showsCutout, !model.showsRetouch, !model.showsDecor { model.redoEdit() }
            }
            shortcut(.leftArrow, []) { if model.showsEditor { model.step(-1) } }
            shortcut(.rightArrow, []) { if model.showsEditor { model.step(1) } }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Nothing is triggered from behind a sheet or an alert.
    private var isFree: Bool {
        !model.showsOptions && !model.showsPaywall && !model.showsPurchases && model.tuning == nil && !model.importingFiles && !model.importingCube
            && !model.showsPhotoPicker && !model.showsAlbumPicker && model.batchPrompt == nil
    }

    /// Open and Save do nothing while a save is running (the save button stops it); the arrow keys still step.
    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers, whileSaving allowed: Bool = true,
                          action: @escaping () -> Void) -> some View {
        Button(action: { if isFree, allowed || !model.exporting { action() } }) { EmptyView() }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
