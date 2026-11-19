import SwiftUI

/// The first screen: the mark, and the one button that brings in photos and movies, from Photos or from Files, and a quiet way to try the bundled samples.
/// Centred at every size with a readable maximum width; on a short, wide screen the mark and the buttons sit side by side.
struct StartView: View {
    @Bindable var model: EditorModel
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34.0
    @ScaledMetric(relativeTo: .body) private var bodySize = 17.0
    @ScaledMetric(relativeTo: .headline) private var buttonSize = 18.0

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let sideBySide = size.height < 500 && size.width > size.height
            let roomy = size.width >= 700
            let mark = min(148, max(72, size.height * (sideBySide ? 0.4 : 0.2)))
            ScrollView {
                Group {
                    if sideBySide {
                        HStack(spacing: 40) {
                            heading(mark: mark).frame(maxWidth: .infinity)
                            actions.frame(maxWidth: 360)
                        }
                        .frame(maxWidth: 820)
                    } else {
                        VStack(spacing: 0) {
                            Spacer(minLength: 24)
                            heading(mark: mark)
                            // A phone keeps the buttons at the thumb; on a wide page they stay with the mark.
                            Spacer(minLength: 24).frame(maxHeight: roomy ? 64 : .infinity)
                            actions
                            if roomy { Spacer(minLength: 24) }
                        }
                        .frame(maxWidth: 440)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func heading(mark: CGFloat) -> some View {
        VStack(spacing: 0) {
            BokkiMark(size: mark)
            Text("BOKKI Filter")
                .font(.system(size: titleSize, weight: .bold, design: .rounded))
                .foregroundStyle(Style.ink)
                .multilineTextAlignment(.center)
                .padding(.top, mark / 6)
            Text("Every city has its own light.")
                .font(.system(size: bodySize, weight: .regular, design: .rounded))
                .foregroundStyle(Style.faded)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            Menu {
                Button { model.showsPhotoPicker = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }
                    .accessibilityIdentifier("bokki.filter.choose.photos")
                Button { model.importingFiles = true } label: { Label("Files", systemImage: "folder") }
                    .accessibilityIdentifier("bokki.filter.choose.files")
                Button { model.showsAlbumPicker = true } label: { Label("Album or day", systemImage: "rectangle.stack") }
                    .accessibilityIdentifier("bokki.filter.choose.album")
            } label: {
                Text("Choose a photo or video")
                    .font(.system(size: buttonSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Style.ink)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.horizontal, 12)
                    .background(.white, in: Capsule())
                    .shadow(color: Style.ink.opacity(0.1), radius: 14, y: 6)
                    .contentShape(Capsule())
            }
            .hoverEffect(.lift)
            .accessibilityIdentifier("bokki.filter.choose")
            // The sample stays with the main button, so a long project list never pushes it off a short screen.
            Button { model.trySample() } label: {
                Text("Try a sample")
                    .font(.system(size: bodySize, weight: .regular, design: .rounded))
                    .foregroundStyle(Style.faded)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            .accessibilityIdentifier("bokki.filter.sample")
            if !model.projects.isEmpty { projectList }
        }
    }

    /// The saved projects: tap to open, hold to delete.
    private var projectList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Projects")
                .font(.system(size: bodySize * 0.85, weight: .semibold, design: .rounded))
                .foregroundStyle(Style.faded)
                .padding(.top, 18)
            ForEach(model.projects.prefix(6)) { project in
                Button { model.openProject(project.id) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name).font(.system(size: bodySize, weight: .semibold, design: .rounded)).foregroundStyle(Style.ink)
                            Text("\(project.count) \(project.count == 1 ? "item" : "items") · \(project.savedAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.system(size: bodySize * 0.8, design: .rounded)).foregroundStyle(Style.faded)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Style.faded)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                }
                .contextMenu {
                    Button(role: .destructive) { model.deleteProject(project.id) } label: { Label("Delete", systemImage: "trash") }
                }
                .accessibilityIdentifier("bokki.filter.project.\(project.id)")
            }
        }
    }
}
