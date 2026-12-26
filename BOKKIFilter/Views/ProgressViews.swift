import SwiftUI

/// From the moment something is picked until it is on screen. A movie may first have to come down from iCloud.
struct OpeningBadge: View {
    let progress: Double

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Style.ink)
            Text("Opening")
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Style.ink)
            if progress > 0 {
                Text(verbatim: "\(Int(progress * 100))%").font(Style.mono(13)).foregroundStyle(Style.faded)
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .floatingSurface(Capsule())
        .allowsHitTesting(false)
    }
}

/// How far a batch is, over the picture: "3 of 12 · about 2 min left".
struct ProgressTextBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Style.ink)
            Text(text)
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Style.ink)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .floatingSurface(Capsule())
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bokki.filter.progress.text")
    }
}

/// What a save did, over the picture for a moment: "Saved to Photos", "48 saved, 2 could not be saved".
struct StatusBadge: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Style.ink)
            Text(text)
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(Style.ink)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 44)
        .floatingSurface(Capsule())
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bokki.filter.status")
    }
}

/// The save button. A tap saves to Photos; the menu (press and hold) offers Save to Files and Share. While a movie or a
/// batch is being made it shows the percentage and stops it; while a photo is made, a spinner that stops it too.
struct ShareButton: View {
    let model: EditorModel

    var body: some View {
        Group {
            if model.exportProgress != nil || model.exporting {
                busy
            } else {
                let disabled = model.isOpeningItem || !model.showsEditor
                Menu {
                    Button { model.shareOrCancel(to: .photos) } label: { Label("Save to Photos", systemImage: "photo.on.rectangle") }
                        .accessibilityIdentifier("bokki.filter.save.photos")
                    Button { model.shareOrCancel(to: .files) } label: { Label("Save to Files", systemImage: "folder") }
                        .accessibilityIdentifier("bokki.filter.save.files")
                    Button { model.shareOrCancel(to: .share) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("bokki.filter.save.share")
                } label: {
                    Text("Save")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(disabled ? Style.faded.opacity(0.65) : .white)
                        .padding(.horizontal, 15)
                        .frame(height: 32)
                        .background {
                            Capsule()
                                .fill(disabled ? Style.ink.opacity(0.06) : Style.ink)
                                .overlay(Capsule().strokeBorder(disabled ? Style.hairline : Color.clear, lineWidth: 1))
                        }
                        .frame(minWidth: 58, minHeight: 44)
                        .contentShape(Rectangle())
                } primaryAction: {
                    model.shareOrCancel(to: .photos)
                }
                .hoverEffect(.highlight)
                // A picture still opening (or a swiped item still loading) could be swapped under the save: it waits until the item is open.
                .disabled(disabled)
                .accessibilityLabel("Save")
                .accessibilityIdentifier("bokki.filter.share")
            }
        }
        .background(AnchorReader())
    }

    private var busy: some View {
        Button {
            model.shareOrCancel()
        } label: {
            Group {
                if let exportProgress = model.exportProgress {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(Int(exportProgress * 100))%").font(Style.mono(12))
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    }
                } else {
                    ProgressView().tint(Style.ink)
                }
            }
            .foregroundStyle(Style.ink)
            .frame(width: 44, height: 44)
        }
        .hoverEffect(.highlight)
        .accessibilityLabel("Cancel saving")
        .accessibilityValue(model.exportProgress.map { "\(Int($0 * 100)) percent" } ?? "")
        .accessibilityIdentifier("bokki.filter.share")
    }
}
