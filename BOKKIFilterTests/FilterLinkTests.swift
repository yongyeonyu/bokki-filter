import Foundation
import Testing
@testable import BOKKIFilter

/// Filter links (`https://bokkiyaw.com/f/<id>`): made only for a real filter id, and read only from the site's own links.
struct FilterLinkTests {
    private let id = "0123456789abcdef01234567"

    @Test func onlyTheExactBYOAConnectAddressIsAccepted() throws {
        let valid = try #require(URL(string: "bokki-byoa-filter://connect"))
        #expect(FilterLink.isBYOAConnect(valid))
        for text in ["bokki-byoa-filter://connect/", "bokki-byoa-filter://connect?token=sample",
                     "bokki-byoa-filter://connect#auth", "bokki-byoa-filter://connect:443",
                     "bokki-byoa-filter://user@connect", "bokki-byoa-filter://connect/execute",
                     "bokki-byoa-filter://authenticate", "bokkifilter://connect", "https://connect"] {
            #expect(!FilterLink.isBYOAConnect(try #require(URL(string: text))), "\(text)")
        }
    }

    @MainActor @Test func byoaLinkOpensExistingSettingsAndPreservesEdit() async throws {
        let url = try #require(URL(string: "bokki-byoa-filter://connect"))
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = [plainLook]
        #expect(model.openFilterLink(url))
        #expect(model.byoaSettingsPending && !model.showsOptions)
        model.launchOfferDecided = true
        model.showsPurchases = true
        model.presentBYOASettingsIfReady()
        #expect(model.byoaSettingsPending && !model.showsOptions)
        model.showsPurchases = false
        model.launchOfferClosed()
        #expect(model.showsOptions && model.optionsPath == [.agents] && !model.byoaSettingsPending)
        #expect(model.openFilterLink(url))
        #expect(model.optionsPath == [.agents])
        model.showsOptions = false
        #expect(model.optionsPath.isEmpty)

        _ = await model.open(try PhotoFixture.make(.init()))
        model.strength = 6
        let edit = model.renderKey
        #expect(model.showsEditor && model.openFilterLink(url))
        #expect(model.showsOptions && model.optionsPath == [.agents])
        #expect(model.renderKey == edit && model.strength == 6)
        let session = try await model.previewAgent.managementHub()
        #expect(session == nil)
    }

    @MainActor @Test func byoaLinkCannotInterruptAnotherOperation() throws {
        let url = try #require(URL(string: "bokki-byoa-filter://connect"))
        let bad = try #require(URL(string: "bokki-byoa-filter://connect?execute=1"))
        let model = EditorModel()
        model.looks = [plainLook]
        model.launchOfferDecided = true
        model.launchCover = false
        model.exporting = true
        #expect(model.openFilterLink(url) && !model.showsOptions && !model.byoaSettingsPending)
        model.exporting = false
        model.importingFiles = true
        #expect(model.openFilterLink(url) && !model.showsOptions && model.importingFiles)
        model.importingFiles = false
        model.showsPhotoPicker = true
        #expect(model.openFilterLink(url) && model.showsPhotoPicker && !model.showsOptions)
        model.showsPhotoPicker = false
        #expect(!model.openFilterLink(bad) && !model.showsOptions && model.optionsPath.isEmpty)
    }

    @MainActor @Test func chartLinkOnlyPresentsOnceWhenIdle() async throws {
        let url = try #require(URL(string: "bokkifilter://chart"))
        let bad = try #require(URL(string: "bokkifilter://chart?strength=8"))
        let model = EditorModel()
        model.looks = [plainLook]
        let accepted = model.openFilterLink(url)
        #expect(accepted && model.chartPickerPending && !model.showsPhotoPicker)
        model.launchOfferDecided = true
        model.showsPurchases = true
        model.presentChartPickerIfReady()
        #expect(model.chartPickerPending && !model.showsPhotoPicker)
        model.showsPurchases = false
        model.launchOfferClosed()
        #expect(model.showsPhotoPicker && !model.chartPickerPending)
        #expect(model.chartPickerActive)
        model.showsPhotoPicker = false
        model.showsPhotoPicker = true
        #expect(!model.chartPickerActive)
        model.showsPhotoPicker = false
        model.presentChartPickerIfReady()
        #expect(!model.showsPhotoPicker)
        let rejected = model.openFilterLink(bad)
        #expect(!rejected && !model.showsPhotoPicker)
        model.openFilterLink(url)
        #expect(model.showsPhotoPicker)
        model.showsPhotoPicker = false
        model.importProgress = 0
        model.openFilterLink(url)
        #expect(!model.showsPhotoPicker && !model.chartPickerPending)
        model.importProgress = nil
        model.exporting = true
        model.openFilterLink(url)
        #expect(!model.showsPhotoPicker && !model.chartPickerPending)
        model.exporting = false
        _ = await model.open(try PhotoFixture.make(.init()))
        #expect(model.showsEditor)
        model.openFilterLink(url)
        #expect(!model.showsPhotoPicker && !model.chartPickerPending)
    }

    @Test func aFilterIdMakesTheSitesLink() {
        #expect(FilterLink.url(for: id)?.absoluteString == "https://bokkiyaw.com/f/0123456789abcdef01234567")
        for wrong in ["", "short", "0123456789ABCDEF01234567", "0123456789abcdef0123456z", "../me/0123456789abcdef01"] {
            #expect(FilterLink.url(for: wrong) == nil, "\(wrong)")
        }
    }

    @Test func theLinksItMakesReadBack() throws {
        let link = try #require(FilterLink.url(for: id))
        #expect(FilterLink.filterID(from: link) == id)
    }

    @Test func linksFromTheSiteAreRead() throws {
        for text in ["https://bokkiyaw.com/f/\(id)", "https://www.bokkiyaw.com/f/\(id)", "https://bokkiyaw.com/f/\(id)/",
                     "https://BOKKIYAW.com/f/\(id)?utm_source=messages", "https://bokkiyaw.com/f/\(id)#card",
                     "https://bokkiyaw.com/f/0123456789ABCDEF01234567", "https://bokkiyaw.com:443/f/\(id)"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == id, "\(text)")
        }
    }

    @Test func otherLinksAreNotFilterLinks() throws {
        for text in ["http://bokkiyaw.com/f/\(id)", "https://evil.example/f/\(id)", "https://bokkiyaw.com.evil.example/f/\(id)",
                     "https://market.bokkiyaw.com/f/\(id)", "https://bokkiyaw.com/products/filter/", "https://bokkiyaw.com/f/",
                     "https://bokkiyaw.com/f/\(id)/photo", "https://bokkiyaw.com/x/\(id)", "https://bokkiyaw.com:8443/f/\(id)",
                     "https://bokkiyaw.com/f/%2E%2E%2Fme", "https://bokkiyaw.com/f/short"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test func theAppsOwnAddressIsRead() throws {
        for text in ["bokkifilter://f/\(id)", "BOKKIFILTER://f/\(id)/", "bokkifilter://f/\(id)?from=kakao",
                     "bokkifilter://f/0123456789ABCDEF01234567"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == id, "\(text)")
        }
        for text in ["bokkifilter://x/\(id)", "bokkifilter://f/short", "bokkifilter://f/", "bokkifilter://f/\(id)/photo",
                     "bokkifilter:///f/\(id)", "bokkifilter://f:80/\(id)", "bokkifilter://me@f/\(id)", "otherapp://f/\(id)"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    /// The scheme the app reads is the one its Info.plist declares.
    @Test func theAppDeclaresItsOwnAddress() throws {
        let types = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]])
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        #expect(schemes == [FilterLink.scheme, FilterLink.byoaScheme])
    }

    @Test func aLinkWhoseLookIsGoneSaysSo() {
        #expect(EditorModel.linkMessage(for: MarketClient.Failure(code: "notFound", message: "That filter is gone.")) == EditorModel.linkGoneMessage)
        #expect(EditorModel.linkMessage(for: .offline) == MarketClient.Failure.offline.message)
    }

    @MainActor @Test func openingSomethingElseIsLeftAlone() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(!model.openFilterLink(URL(string: "https://bokkiyaw.com/products/filter/")!))
        #expect(!model.market.shows)
    }
}

@MainActor @Suite(.serialized)
struct CreatorProjectTests {
    private let id = UUID()
    private func bytes(_ entries: [(Int, String, Double)], version: Int = 1) throws -> Data {
        let assets = entries.map { number, role, time -> [String: Any] in
            ["localIdentifier": "synthetic-\(number)", "kind": "photo", "capturedAt": time,
             "role": role, "duration": 0]
        }
        return try JSONSerialization.data(withJSONObject: ["version": version, "id": id.uuidString, "name": "Edit",
                                                           "updatedAt": 1800000000, "assets": assets])
    }

    #if DEBUG
    @Test func deviceProbeOnlyEmitsFixedStates() {
        #expect(CreatorProbe.allCases.map(\.rawValue) == [
            "ready", "received", "folderRequired", "unavailable", "photosDenied", "opened"
        ])
    }
    #endif

    @Test func onlyUnambiguousPairsPreferProcessed() throws {
        let reader = FakePhotoLibraryReader(items: 5)
        let data = try bytes([(2, "primary", 3), (0, "original", 1), (1, "processed", 1.0001), (2, "primary", 3),
                              (3, "original", 4), (4, "processed", 4), (9, "processed", 4)])
        let project = try CreatorProject.decode(data, expected: id)
        let result = try reader.creatorItems(project)
        #expect(result.items.map(\.id) == ["synthetic-1", "synthetic-2", "synthetic-3", "synthetic-4"])
        #expect(result.paired == 1 && result.duplicates == 1 && result.missing == 1)
        let missing = try FakePhotoLibraryReader(items: 1).creatorItems(project)
        #expect(missing.items.map(\.id) == ["synthetic-0"])
        #expect(throws: CreatorProject.Failure.self) { try CreatorProject.decode(data, expected: UUID()) }
        let conflict = try bytes([(0, "original", 1), (0, "processed", 1)])
        #expect(throws: CreatorProject.Failure.self) { try CreatorProject.decode(conflict, expected: self.id) }
        let bad = try bytes([], version: 2)
        #expect(throws: CreatorProject.Failure.self) { try CreatorProject.decode(bad, expected: self.id) }
        let unsafe = try bytes([(1,"unknown",0)])
        #expect(throws: CreatorProject.Failure.self) { try CreatorProject.decode(unsafe, expected: self.id) }
    }

    @Test func firstFolderSelectionResumesOnlyTheRequestedProjectOnce() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        let folder = base.appendingPathComponent(CreatorProject.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let file = folder.appendingPathComponent(id.uuidString).appendingPathExtension(CreatorProject.suffix)
        try bytes([(1, "primary", 1)]).write(to: file)
        let prefs = try #require(UserDefaults(suiteName: id.uuidString))
        defer { prefs.removePersistentDomain(forName: id.uuidString) }
        let model = EditorModel(defaults: prefs)
        model.looks = [plainLook]
        model.launchOfferDecided = true
        model.launchCover = false
        let reader = FakePhotoLibraryReader(items: 4, access: .limited)
        model.libraryReader = reader
        let link = try #require(URL(string: "bokkifilter://creator/" + id.uuidString))
        model.openFilterLink(link)
        await model.importTask?.value
        #expect(model.creatorRetry?.id == id && reader.fetchedNames.isEmpty)
        model.message = nil
        model.importingFiles = true
        let competingLink = try #require(URL(string: "bokkifilter://creator/" + UUID().uuidString))
        let chart = try #require(URL(string: "bokkifilter://chart"))
        let market = try #require(URL(string: "bokkifilter://f/0123456789abcdef01234567"))
        for other in [competingLink, file, chart, market] {
            let handled = model.openFilterLink(other)
            #expect(handled && model.creatorRetry?.id == id && model.creatorPending == nil)
            #expect(!model.isOpeningItem && !model.market.shows && !model.showsPhotoPicker)
        }
        model.importingFiles = false
        model.importFiles(.success([folder]))
        await model.importTask?.value
        #expect(model.creatorRetry == nil && model.creatorSource?.id == "synthetic-1")
        #expect(reader.fetchedNames == ["IMG_00001.jpg"])
        model.closeAll()
        model.message = nil
        let connection = prefs.data(forKey: CreatorProject.bookmarkKey)
        #expect(connection != nil)
        model.creatorRetry = (UUID(), .now.advanced(by: .seconds(60)))
        model.importFiles(.success([base]))
        await model.importTask?.value
        #expect(!model.showsEditor && model.creatorRetry == nil)
        #expect(prefs.data(forKey: CreatorProject.bookmarkKey) == connection)
        #expect(model.message == CreatorProject.Failure.missing.localizedDescription)
        model.message = nil
        model.creatorRetry = (id, .now.advanced(by: .seconds(-1)))
        model.importFiles(.success([base]))
        await model.importTask?.value
        #expect(!model.showsEditor && reader.fetchedNames.count == 1)
        #expect(model.message?.contains("connected") == true)
        model.creatorRetry = (id, .now.advanced(by: .seconds(60)))
        model.openFilterLink(try #require(URL(string: "bokkifilter://chart")))
        #expect(model.creatorRetry == nil)
    }

    @Test func localDocumentAndFolderLinksUseOnlyRequestedReferences() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
        let folder = base.appendingPathComponent(CreatorProject.folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let file = folder.appendingPathComponent(id.uuidString).appendingPathExtension(CreatorProject.suffix)
        let data = try bytes([(1, "primary", 1)])
        try data.write(to: file)
        let link = try #require(URL(string: "bokkifilter://creator/" + id.uuidString))
        #expect(CreatorProject.linkedID(link) == id)
        #expect(CreatorProject.linkedID(link.appendingPathComponent("extra")) == nil)
        let invalid = try #require(URL(string: link.absoluteString + "?source=other"))
        #expect(CreatorProject.linkedID(invalid) == nil)
        let prefs = try #require(UserDefaults(suiteName: id.uuidString))
        defer { prefs.removePersistentDomain(forName: id.uuidString) }
        let model = EditorModel(defaults: prefs)
        model.looks = [plainLook]
        model.launchOfferDecided = true
        model.launchCover = false
        let reader = FakePhotoLibraryReader(items: 4, access: .limited)
        model.libraryReader = reader
        model.importFiles(.success([base]))
        await model.importTask?.value
        #expect(prefs.data(forKey: CreatorProject.bookmarkKey) != nil)
        #expect(reader.fetchedNames.isEmpty)
        model.message = nil
        model.openFilterLink(link)
        await model.importTask?.value
        #expect(model.showsEditor && model.creatorSource?.id == "synthetic-1")
        #expect(reader.fetchedNames == ["IMG_00001.jpg"])
        model.openFilterLink(file)
        #expect(model.creatorPending == nil && model.creatorSource?.id == "synthetic-1")
        model.closeAll()
        model.message = nil
        model.libraryReader = FakePhotoLibraryReader(items: 3, access: .denied("Denied"))
        model.importFiles(.success([file]))
        await model.importTask?.value
        #expect(model.photosAccessMessage == EditorModel.creatorAccessNote && !model.showsEditor)
        model.openFilterLink(link)
        #expect(model.creatorPending == nil && !model.isOpeningItem)
        model.photosAccessMessage = nil
        model.libraryReader = FakePhotoLibraryReader(items: 1, access: .limited)
        model.openFilterLink(link)
        await model.importTask?.value
        #expect(model.photosAccessMessage?.contains("Settings") == true && !model.showsEditor)
        model.photosAccessMessage = nil
        model.libraryReader = FakePhotoLibraryReader(items: 3, access: .denied(PhotoLibraryReader.restrictedReadNote))
        model.openFilterLink(link)
        await model.importTask?.value
        #expect(model.message == PhotoLibraryReader.restrictedReadNote && model.photosAccessMessage == nil)
        model.message = nil
        model.libraryReader = FakePhotoLibraryReader(items: 3, access: .limited)
        model.openFilterLink(link)
        await model.importTask?.value
        #expect(model.showsEditor && model.creatorSource?.id == "synthetic-1")
        model.closeAll()
        let untouched = try Data(contentsOf: file)
        #expect(untouched == data)
    }
}
