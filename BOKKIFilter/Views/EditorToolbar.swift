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
            HStack(spacing: 8) {
                BokkiMark(size: 24)
                if showsName {
                    Text("BOKKI Filter")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Style.ink)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Spacer(minLength: 8)
            // Only once a camera's log footage has been measured and the conversion ships with the app.
            if model.video != nil, DLogConversion.action6 != nil {
                Button {
                    model.convertsLog.toggle()
                } label: {
                    Text("LOG")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(model.convertsLog ? Style.ink : Style.faded)
                        .frame(width: 36, height: 36)
                        .background { if model.convertsLog { Circle().fill(Style.yellow) } }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Convert D-Log footage")
                .accessibilityValue(model.convertsLog ? "On" : "Off")
            }
            Menu {
                Button { model.showsPhotoPicker = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }
                    .accessibilityIdentifier("bokki.filter.choose.photos")
                Button { model.importingFiles = true } label: { Label("Files", systemImage: "folder") }
                    .accessibilityIdentifier("bokki.filter.choose.files")
            } label: {
                Image(systemName: "photo")
                    .font(.system(size: 19))
                    .foregroundStyle(Style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            // Opening something else would pull the files out from under a running save.
            .disabled(model.exporting)
            .accessibilityLabel("Choose another photo or video")
            .accessibilityIdentifier("bokki.filter.choose.more")
            Button { model.showsOptions = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 19))
                    .foregroundStyle(Style.ink)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .hoverEffect(.highlight)
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityLabel("Export options")
            .accessibilityIdentifier("bokki.filter.options")
            ShareButton(model: model)
        }
    }
}
