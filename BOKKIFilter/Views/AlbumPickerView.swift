import SwiftUI

/// The sheet where the person picks an album or a day. Tapping a row loads its items and offers "Use these".
struct AlbumPickerView: View {
    let reader: any PhotoLibraryReading
    let onPick: (LibraryGroup, [LibraryItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private static let confirmationID = "bokki.filter.album.confirmation"

    private enum Mode: String, CaseIterable, Identifiable {
        case albums = "Albums", days = "Days"
        var id: String { rawValue }
    }

    private enum Phase: Equatable {
        case loading
        case denied(String)
        case ready
    }

    @State private var phase = Phase.loading
    @State private var limited = false
    @State private var mode = Mode.albums
    @State private var albums: [LibraryGroup] = []
    @State private var days: [LibraryGroup] = []
    @State private var chosen: LibraryGroup?
    @State private var items: [LibraryItem]?
    @State private var loadTask: Task<Void, Never>?
    /// Rows come and go as the list scrolls; their pictures are kept here so a row that comes back does not ask again.
    @State private var thumbnails = GroupThumbnails()

    var body: some View {
        NavigationStack {
            ZStack {
                Style.paper.ignoresSafeArea()
                VStack(spacing: 12) {
                    if phase == .ready {
                        Picker("Show", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("bokki.filter.album.kind")
                        .padding(.horizontal, 16)
                        if limited { limitedNote }
                    }
                    content
                }
                .padding(.top, 8)
            }
            .navigationTitle("Album or day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("bokki.filter.album.close")
                }
            }
        }
        .accessibilityIdentifier("bokki.filter.album.sheet")
        .task { await load() }
        .onChange(of: mode) { _, _ in select(nil) }
        .onDisappear { loadTask?.cancel() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ProgressView("Loading your library")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Style.faded)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .denied(let message):
            VStack(spacing: 16) {
                Text(message)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Style.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("bokki.filter.album.denied")
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Open Settings")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Style.ink)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 48)
                        .background(.white, in: Capsule())
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("bokki.filter.album.settings")
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready:
            let list = mode == .albums ? albums : days
            if list.isEmpty {
                Text(mode == .albums ? "No albums with photos or videos." : "No days with photos or videos.")
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Style.faded)
                    .multilineTextAlignment(.center)
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("bokki.filter.album.empty")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(list) { group in
                                row(group)
                                if chosen?.id == group.id { confirmation(group).id(Self.confirmationID) }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        .frame(maxWidth: 640)
                        .frame(maxWidth: .infinity)
                    }
                    // On a small screen or with large text the answer opens below the visible part: bring it in.
                    .onChange(of: items?.count) { _, count in
                        guard count != nil else { return }
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.confirmationID, anchor: .center) }
                    }
                }
            }
        }
    }

    private var limitedNote: some View {
        Text("Limited access: only the photos you allowed are listed.")
            .font(.system(.footnote, design: .rounded))
            .foregroundStyle(Style.faded)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("bokki.filter.album.limited")
    }

    private func row(_ group: LibraryGroup) -> some View {
        let isChosen = chosen?.id == group.id
        return Button { select(isChosen ? nil : group) } label: {
            HStack(spacing: 12) {
                GroupThumbnail(reader: reader, group: group, cache: thumbnails)
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.title)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(Style.ink)
                        .lineLimit(2)
                    Text(group.count == 1 ? "1 item" : "\(group.count) items")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Style.faded)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(isChosen ? Style.sky.opacity(0.55) : Color.white, in: RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("bokki.filter.album.row.\(group.id)")
    }

    private func confirmation(_ group: LibraryGroup) -> some View {
        VStack(spacing: 12) {
            if let items {
                if items.isEmpty {
                    Text("Nothing to filter here.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Style.faded)
                } else {
                    Text(Self.summary(for: items))
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Style.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("bokki.filter.album.summary")
                    Text("Results go to a new album named \(group.resultAlbumTitle).")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Style.faded)
                        .multilineTextAlignment(.center)
                    Button {
                        onPick(group, items)
                        dismiss()
                    } label: {
                        Text("Use these")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Style.ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Style.yellow, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .accessibilityIdentifier("bokki.filter.album.use")
                }
            } else {
                ProgressView()
                    .accessibilityLabel("Loading items")
                    .frame(minHeight: 44)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
    }

    /// "12 items · about 3 min of video" (the video part only when there is video).
    static func summary(for items: [LibraryItem]) -> String {
        let estimate = PhotoLibraryReader.estimate(items)
        var text = estimate.count == 1 ? "1 item" : "\(estimate.count) items"
        if estimate.videoSeconds > 0 {
            text += " · about \(max(1, Int((estimate.videoSeconds / 60).rounded()))) min of video"
        }
        return text
    }

    private func select(_ group: LibraryGroup?) {
        loadTask?.cancel()
        chosen = group
        items = nil
        guard let group else { return }
        loadTask = Task {
            let loaded = await reader.items(in: group)
            // Still the row the person chose?
            guard !Task.isCancelled, chosen?.id == group.id else { return }
            items = loaded
        }
    }

    private func load() async {
        let access = await reader.requestReadAccess()
        switch access {
        case .denied(let message):
            phase = .denied(message)
        case .full, .limited:
            limited = access == .limited
            let found = await reader.groups()
            guard !Task.isCancelled else { return }
            albums = found.albums
            days = found.days
            phase = .ready
        }
    }
}

/// A group's picture, loaded when its row appears.
/// Pictures of the rows already loaded, by group.
final class GroupThumbnails {
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.countLimit = 300 }
    func image(for id: String) -> UIImage? { cache.object(forKey: id as NSString) }
    func store(_ image: UIImage, for id: String) { cache.setObject(image, forKey: id as NSString) }
}

private struct GroupThumbnail: View {
    let reader: any PhotoLibraryReading
    let group: LibraryGroup
    let cache: GroupThumbnails
    @State private var image: UIImage?

    private var symbol: String {
        if case .day = group.kind { return "calendar" }
        return "photo"
    }

    var body: some View {
        ZStack {
            Style.sky.opacity(0.4)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: symbol)
                    .foregroundStyle(Style.faded)
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
        .accessibilityHidden(true)
        // Started when the row appears and cancelled when it scrolls away (the request to the library goes with it).
        .task(id: group.id) {
            if let known = cache.image(for: group.id) { image = known; return }
            guard let loaded = await reader.thumbnail(for: group, side: 52), !Task.isCancelled else { return }
            cache.store(loaded, for: group.id)
            image = loaded
        }
    }
}
