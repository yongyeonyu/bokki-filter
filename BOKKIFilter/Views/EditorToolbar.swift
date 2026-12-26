import SwiftUI

struct EditorToolbar: View {
    @Bindable var model: EditorModel

    var body: some View {
        // The name goes first when the row is too narrow for the name and every button.
        ViewThatFits(in: .horizontal) {
            row(showsName: true)
            row(showsName: false)
        }
    }

    private func row(showsName: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                BokkiMark(size: 20)
                if showsName {
                    Text("BOKKI")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Style.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.leading, 12)
            Spacer(minLength: 8)
            // Apple Log is found by itself and always converted: the button then shows it and cannot be switched off. D-Log has
            // no tag, so it is switched on by hand, once a camera's log footage has been measured and the conversion ships.
            if model.video != nil, model.detectedLog != nil || DLogConversion.action6 != nil {
                let detected = model.detectedLog != nil
                let isOn = detected || model.convertsLog
                Button {
                    if !detected {
                        if let camera = model.slateCamera, model.slateInput == nil {
                            model.message = model.missingInputText(camera)
                            return
                        }
                        model.convertsLog.toggle()
                        FilterAnalytics.feature("dlog", "convert", ["value_bucket": model.convertsLog ? "on" : "off"])
                    }
                } label: {
                    Text("LOG")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.3)
                        .foregroundStyle(isOn ? .white : Style.faded)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(Capsule().fill(isOn ? Style.ink : Style.ink.opacity(0.06)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(detected || model.lookSlate?.isLog == false || model.isOpeningItem || model.exporting || model.installingInput)
                .hoverEffect(.highlight)
                .accessibilityLabel(detected ? "Log footage detected" : "Convert D-Log footage")
                .accessibilityValue(model.slateStatus ?? (isOn ? "On" : "Off"))
                .accessibilityIdentifier("bokki.filter.log")
            }
            Menu {
                Button { model.showsPhotoPicker = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }
                    .accessibilityIdentifier("bokki.filter.choose.photos")
                Button { model.importingFiles = true } label: { Label("Files", systemImage: "folder") }
                    .accessibilityIdentifier("bokki.filter.choose.files")
                Button { model.showsAlbumPicker = true } label: { Label("Album or day", systemImage: "rectangle.stack") }
                    .accessibilityIdentifier("bokki.filter.choose.album")
                Button { model.startCollage() } label: { Label("Collage", systemImage: "square.grid.2x2") }
                    .accessibilityIdentifier("bokki.filter.collage")
            } label: {
                toolbarIcon("plus", weight: .medium)
            }
            .hoverEffect(.highlight)
            // Opening something else would pull the files out from under a running save.
            .disabled(model.exporting)
            .accessibilityLabel("Choose another photo or video")
            .accessibilityIdentifier("bokki.filter.choose.more")
            Button { model.showsOptions = true } label: {
                toolbarIcon("gearshape")
            }
            .hoverEffect(.highlight)
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityLabel("Export options")
            .accessibilityIdentifier("bokki.filter.options")
            ShareButton(model: model)
                .padding(.horizontal, 2)
            // Moved from top-left to sit immediately left of Profile (and on the far right while Profile is disabled, 대표 2026-12-25).
            Button { model.showsPurchases = true } label: {
                toolbarIcon("bag")
            }
            .hoverEffect(.highlight)
            .accessibilityLabel("Purchases")
            .accessibilityIdentifier("bokki.filter.purchases.open")
            // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable Profile & Points button:
            /*
            Button { model.showsPoints = true } label: {
                // The profile photo once there is one; the person symbol until then.
                Group {
                    if let photo = model.market.me?.avatar {
                        MarketAvatar(model: model, path: photo, size: 26, symbolColor: Style.ink)
                    } else {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 21))
                            .foregroundStyle(Style.ink)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            .accessibilityLabel("Profile and points")
            .accessibilityIdentifier("bokki.filter.points.open")
            */
        }
        .padding(.trailing, 6)
    }

    private func toolbarIcon(_ systemName: String, weight: Font.Weight = .regular) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: weight))
            .foregroundStyle(Style.ink)
            .frame(width: 32, height: 32)
            .background(Circle().fill(Color.white.opacity(0.92)))
            .overlay(Circle().strokeBorder(Style.hairline, lineWidth: 1))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}
