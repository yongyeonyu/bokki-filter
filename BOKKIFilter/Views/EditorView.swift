import SwiftUI

/// The editor: toolbar, the picture, graphs, the look's name and strength, and the looks.
///
/// The arrangement follows the size it is given (`EditorLayoutMode`). This view reads nothing from the model itself:
/// every part observes only what it draws, so a slider tick redraws the picture and the graphs, not the whole tree.
/// The model lives above, so turning the device or unfolding it keeps the open item, the look and the playback.
struct EditorView: View {
    let model: EditorModel
    /// The top row's buttons have room round their marks already, so the row sits closer to the sides than what is under it.
    static let toolbarMargin: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var typeScale = 1.0
    @FocusState private var pictureFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let metrics = EditorMetrics.make(size: proxy.size, typeScale: typeScale)
            switch metrics.mode {
            case .stacked: stacked(metrics)
            case .landscape, .wide: sideBySide(metrics)
            }
        }
    }

    // MARK: Stacked

    private func stacked(_ metrics: EditorMetrics) -> some View {
        VStack(spacing: 0) {
            EditorToolbar(model: model)
                .padding(.horizontal, Self.toolbarMargin).padding(.top, 6)
                .frame(maxWidth: metrics.contentWidth)
            picture.padding(.vertical, 10)
            // A real container, not a Group: a Group hands the modifiers below to each branch, so the panel over the controls
            // would be made anew when the branch changes (the keyboard shortens the editor), and the Decorate text field lost
            // its focus and its new, still-empty words with it.
            VStack(spacing: 0) {
                if metrics.scrollsControls {
                    ScrollView {
                        stackedControls(metrics)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: metrics.controlsMaxHeight)
                } else {
                    stackedControls(metrics)
                }
            }
            .frame(maxWidth: metrics.contentWidth)
            .lightPanelOver(model)
        }
        .frame(maxWidth: .infinity)
    }

    private func stackedControls(_ metrics: EditorMetrics) -> some View {
        let deckHeight = metrics.carouselHeight + 35
        return VStack(spacing: 0) {
            if metrics.showsScopes, !model.hidesGraphs {
                ScopesPanel(model: model).padding(.horizontal, 20).padding(.bottom, 8)
            }
            LookSign(model: model).padding(.horizontal, 20).padding(.bottom, 4)
            RawControl(model: model).padding(.horizontal, 20).padding(.bottom, 2)
            Rectangle()
                .fill(Style.hairline)
                .frame(height: 1)
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
            // Explicit shared height keeps the picture fixed across Looks <-> Tools without leaving a hidden ScrollView underneath.
            Group {
                if model.deckTab == .looks {
                    VStack(spacing: 0) {
                        GroupChips(model: model)
                            .padding(.bottom, 3)
                        LookCarousel(model: model, metrics: metrics)
                    }
                } else {
                    ToolsGrid(model: model, columnsCount: 4)
                        .padding(.horizontal, 20)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(height: deckHeight)
            EditorDeckPicker(model: model, horizontalMargin: 20)
                .padding(.top, 4)
                .padding(.bottom, 2)
        }
    }

    // MARK: Side by side

    private func sideBySide(_ metrics: EditorMetrics) -> some View {
        HStack(spacing: 0) {
            picture.padding(10)
            Divider().opacity(0.35)
            VStack(spacing: 0) {
                EditorToolbar(model: model).padding(.horizontal, Self.toolbarMargin).padding(.top, 6)
                // A real container for the same reason as in `stacked`.
                VStack(spacing: 0) {
                    if metrics.pinsControls {
                        VStack(spacing: 0) {
                            sideControls(metrics)
                            if model.deckTab == .looks {
                                GroupChips(model: model, horizontalMargin: 16).padding(.bottom, 4)
                                ScrollView { LookGrid(model: model, metrics: metrics).padding(.top, 4) }
                                    .scrollBounceBehavior(.basedOnSize)
                            } else {
                                ScrollView {
                                    ToolsGrid(model: model, columnsCount: 4)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                }
                                .scrollBounceBehavior(.basedOnSize)
                            }
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 0) {
                                sideControls(metrics)
                                if model.deckTab == .looks {
                                    GroupChips(model: model, horizontalMargin: 16).padding(.bottom, 4)
                                    LookGrid(model: model, metrics: metrics, scrollsToSelection: false).padding(.top, 4)
                                } else {
                                    ToolsGrid(model: model, columnsCount: 4)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                }
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                    EditorDeckPicker(model: model, horizontalMargin: 14)
                        .padding(.vertical, 4)
                }
                .lightPanelOver(model)
            }
            .frame(width: metrics.panelWidth)
        }
    }

    /// Look header, inline strength, optional graphs and RAW row.
    private func sideControls(_ metrics: EditorMetrics) -> some View {
        VStack(spacing: 0) {
            LookSign(model: model, inlineStrengthWidth: 136)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            if !model.hidesGraphs {
                ScopesPanel(model: model, compact: metrics.mode == .landscape)
                    .padding(.horizontal, 16).padding(.vertical, metrics.mode == .landscape ? 2 : 8)
            }
            RawControl(model: model).padding(.horizontal, 16)
            Rectangle()
                .fill(Style.hairline)
                .frame(height: 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 2)
        }
    }

    // MARK: Picture

    /// The picture. Space held shows it as it came, like a press.
    private var picture: some View {
        PictureSurface(model: model)
            .focusable()
            .focused($pictureFocused)
            .focusEffectDisabled()
            .onKeyPress(.space, phases: [.down, .up]) { press in
                model.pressChanged(press.phase == .down)
                return .handled
            }
            .onAppear { pictureFocused = true }
    }
}

/// While the light panel is open it covers everything under the picture (graphs, name, strength, looks). The controls stay laid out
/// but unseen, so the area keeps its size and the picture above does not change size when the panel opens or closes.
private struct LightPanelOver: ViewModifier {
    let model: EditorModel

    func body(content: Content) -> some View {
        // The Decorate panel covers the same place in the same way.
        let covered = model.showsLight || model.showsDecor || model.showsPicture
        content
            .opacity(covered ? 0 : 1)
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            .overlay {
                if model.showsLight, model.store.hasPro, model.photo != nil || model.video != nil {
                    LightPanel(model: model)
                } else if model.showsDecor, model.store.hasPro, model.canDecorate {
                    DecorPanel(model: model)
                } else if model.showsPicture, model.store.hasPro, model.photo != nil || model.video != nil {
                    // Crop and Adjust take the same place (2026-12-01).
                    PicturePanel(model: model)
                }
            }
    }
}

private extension View {
    func lightPanelOver(_ model: EditorModel) -> some View { modifier(LightPanelOver(model: model)) }
}
