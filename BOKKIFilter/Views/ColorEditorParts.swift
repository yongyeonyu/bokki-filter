import CameraLUTRender
import SwiftUI

/// The curve of the grey ramp as the look makes it, with three handles on it: the dark end, the contrast and the light end.
/// A drag changes the recipe's own `shadows`, `contrast` and `highlights`, so the curve drawn is always the real one.
struct CurveEditor: View {
    let scopes: LookScopes?
    @Binding var recipe: CameraLUTRecipe
    let ink: Color
    let tint: Color
    let onChange: () -> Void
    /// The value a handle had when it was taken, so the drag measures from there.
    @State private var taken: [Int: Double] = [:]
    private let height: CGFloat = 150

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Canvas { context, size in draw(&context, size) }
                ForEach(0..<CameraLUTRecipe.curvePoints, id: \.self) { index in
                    knob(index, size: size)
                }
            }
        }
        .frame(height: height)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.curve")
    }

    private func y(at position: Double, in size: CGSize) -> CGFloat {
        guard let values = scopes?.curves[1], values.count > 1 else { return size.height * (1 - position) }
        let i = min(values.count - 1, max(0, Int((position * Double(values.count - 1)).rounded())))
        return size.height * (1 - CGFloat(values[i]))
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        var straight = Path()
        straight.move(to: CGPoint(x: 0, y: size.height))
        straight.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(straight, with: .color(ink.opacity(0.16)), lineWidth: 1)
        guard let values = scopes?.curves[1], values.count > 1 else { return }
        var path = Path()
        for (i, value) in values.enumerated() {
            let point = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: size.height * (1 - CGFloat(value)))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(ink), lineWidth: 2)
    }

    /// One of the curve's seven points, from the dark end to the light: drag it up or down to lift or sink that tone.
    private func knob(_ index: Int, size: CGSize) -> some View {
        let position = CustomRecipe.curvePositions[index]
        let value = CustomRecipe.curveValue(at: index, in: recipe)
        return Circle()
            .fill(value == 0 ? tint.opacity(0.75) : tint)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .frame(width: 20, height: 20)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(x: size.width * position, y: y(at: position, in: size))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = taken[index] ?? CustomRecipe.curveValue(at: index, in: recipe)
                    taken[index] = start
                    CustomRecipe.draggedCurve(index, from: start, delta: -drag.translation.height / size.height, in: &recipe)
                    onChange()
                }
                .onEnded { _ in taken[index] = nil })
            .accessibilityLabel("Curve point \(index + 1) of \(CameraLUTRecipe.curvePoints)")
            .accessibilityValue("\(Int((value / CustomRecipe.curveLimit * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                let step = CustomRecipe.curveLimit * 0.1 / CustomRecipe.curveReach
                var next = recipe
                CustomRecipe.draggedCurve(index, from: value, delta: direction == .increment ? step : -step, in: &next)
                recipe = next
                onChange()
            }
            .accessibilityIdentifier("bokki.filter.curve.point.\(index)")
    }
}

/// The colour chart: the spectrum with six ranges. Choose one, then turn its hue, saturation and lightness.
struct ColorChart: View {
    let scopes: LookScopes?
    @Binding var recipe: CameraLUTRecipe
    let ink: Color
    let tint: Color
    let onChange: () -> Void
    @State private var chosen = 0

    private static let swatches: [Color] = [
        Color(hue: 0.0, saturation: 0.8, brightness: 0.95), Color(hue: 0.14, saturation: 0.85, brightness: 0.95),
        Color(hue: 0.33, saturation: 0.75, brightness: 0.8), Color(hue: 0.5, saturation: 0.7, brightness: 0.9),
        Color(hue: 0.62, saturation: 0.75, brightness: 0.95), Color(hue: 0.85, saturation: 0.7, brightness: 0.9),
    ]

    var body: some View {
        let change = CustomRecipe.change(in: recipe, range: chosen)
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(CustomRecipe.ranges.indices, id: \.self) { index in
                    let edited = !CustomRecipe.change(in: recipe, range: index).isNeutral
                    Button { chosen = index } label: {
                        Circle().fill(Self.swatches[index])
                            .frame(width: 26, height: 26)
                            .overlay(Circle().stroke(chosen == index ? ink : .white, lineWidth: chosen == index ? 3 : 2))
                            .overlay(alignment: .topTrailing) { if edited { Circle().fill(ink).frame(width: 8, height: 8) } }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(CustomRecipe.ranges[index].name)
                    .accessibilityAddTraits(chosen == index ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.chart.range.\(index)")
                }
            }
            row("Hue", value: change.hueShift, range: -90...90, neutral: 0, id: "hue") { $0.hueShift = $1 }
            row("Saturation", value: change.chroma, range: 0...3, neutral: 1, id: "saturation") { $0.chroma = $1 }
            row("Lightness", value: change.lightness, range: -0.3...0.3, neutral: 0, id: "lightness") { $0.lightness = $1 }
        }
    }

    private func row(_ title: String, value: Double, range: ClosedRange<Double>, neutral: Double, id: String,
                     set: @escaping (inout CustomRecipe.Change, Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 80, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { new in
                var next = CustomRecipe.change(in: recipe, range: chosen)
                set(&next, new)
                CustomRecipe.setChange(next, range: chosen, in: &recipe)
                onChange()
            }), in: range)
            .accessibilityLabel("\(CustomRecipe.ranges[chosen].name) \(title.lowercased())")
            .accessibilityIdentifier("bokki.filter.chart.\(id)")
            Text(verbatim: String(format: "%+.0f", (value - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}

/// Everything else the recipe can do: the dark and light ends' colour, twists, the pull toward a few hues, density, flip, skin.
struct AdvancedColor: View {
    @Binding var recipe: CameraLUTRecipe
    let onChange: () -> Void

    var body: some View {
        DisclosureGroup("More") {
            VStack(spacing: 2) {
                row("Dark warmth", \.shadowWarmth, -0.08...0.08, 0)
                row("Light warmth", \.highlightWarmth, -0.08...0.08, 0)
                row("Dark tint", \.shadowTint, -0.08...0.08, 0)
                row("Light tint", \.highlightTint, -0.08...0.08, 0)
                row("Hue by light", \.lightnessTwist, -120...120, 0)
                row("Hue by colour", \.chromaTwist, -300...300, 0)
                row("Hue pull", \.attractorStrength, 0...1, 0)
                row("Hue points", \.attractors, 0...12, 0, step: 1)
                row("Pull at", \.attractorHue, 0...360, 0)
                row("Density", \.chromaDensity, 0...1.5, 0)
                row("Flip light", \.lightnessFlip, 0...1, 0)
                row("Skin care", \.skinProtection, 0...1, 0)
                row("Exposure", \.exposure, -1.5...1.5, 0)
            }
            if !recipe.bands.isEmpty { ranges }
            steps
        }
        .font(.system(.subheadline, design: .rounded))
        .accessibilityIdentifier("bokki.filter.advanced")
    }

    /// Each colour range the chart made, in full: how wide it reaches, which colours and tones it touches, how far it goes.
    private var ranges: some View {
        DisclosureGroup("Colour ranges") {
            ForEach(recipe.bands.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.rangeName(hue: recipe.bands[i].hue))
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .padding(.top, 6)
                    row("Centre", \.bands[i].hue, 0...360, 0)
                    row("Full width", \.bands[i].full, 5...60, 25)
                    row("Fade width", \.bands[i].fade, 5...120, 55)
                    row("From colour", \.bands[i].chromaLow, 0...0.4, 0.02)
                    row("To colour", \.bands[i].chromaHigh, 0...0.4, 0.05)
                    row("From dark", \.bands[i].lightnessLow, -1...2, -1)
                    row("To light", \.bands[i].lightnessHigh, -1...2, 2)
                    row("Hue", \.bands[i].hueShift, -90...90, 0)
                    row("Colour", \.bands[i].chroma, 0...3, 1)
                    row("Light", \.bands[i].lightness, -0.3...0.3, 0)
                    row("Colour cap", \.bands[i].chromaCeiling, 0.05...10, 10)
                }
            }
        }
        .accessibilityIdentifier("bokki.filter.advanced.ranges")
    }

    /// Colours a table cannot make: hues kept to a few steps, tones pushed to a few levels, a part of the spectrum turned over.
    private var steps: some View {
        DisclosureGroup("Steps and folds") {
            VStack(alignment: .leading, spacing: 2) {
                if !CameraLUTHighPerformance.isEnabled {
                    Text("This iPhone shows the look without these. Newer iPhones show them.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
                row("Hue steps", \.hueSteps, 0...24, 0, step: 1)
                if recipe.hueSteps >= 1 {
                    row("Steps at", \.hueStepOffset, 0...360, 0)
                    row("Left out", \.droppedChroma, 0...1, 1)
                    row("Sharpness", \.stepSharpness, 0...1, 0.7)
                    stepMask
                }
                row("Tone steps", \.toneSteps, 0...8, 0, step: 1)
                if recipe.toneSteps >= 2 {
                    row("Lean", \.toneBias, -1...1, 0)
                    row("Tone pull", \.toneStepStrength, 0...1, 0)
                    toggle("Toward grey", \.toneTowardMiddle)
                }
                row("Fold width", \.foldWidth, 0...180, 0)
                if recipe.foldWidth > 0 {
                    row("Fold at", \.foldHue, 0...360, 0)
                    toggle("Overlap", \.foldOverlaps)
                }
            }
        }
        .accessibilityIdentifier("bokki.filter.advanced.steps")
    }

    /// One chip per hue step: on keeps its colour, off takes it out (by "Left out").
    private var stepMask: some View {
        let count = Int(recipe.hueSteps)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Kept colours").font(.system(.footnote, design: .rounded))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 6)], spacing: 6) {
                ForEach(0..<count, id: \.self) { step in
                    let kept = Self.keeps(step, mask: recipe.hueStepMask)
                    let hue = (recipe.hueStepOffset + Double(step) * 360 / Double(max(count, 1))).truncatingRemainder(dividingBy: 360)
                    Button {
                        recipe.hueStepMask = Self.toggled(step, mask: recipe.hueStepMask, count: count)
                        onChange()
                    } label: {
                        Circle()
                            .fill(Color(hue: Self.screenHue(hue), saturation: kept ? 0.75 : 0.1, brightness: kept ? 0.9 : 0.75))
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(.primary.opacity(kept ? 0.5 : 0.15), lineWidth: kept ? 2 : 1))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Step \(step + 1)")
                    .accessibilityAddTraits(kept ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// A mask of 0 keeps every step; otherwise a set bit keeps that step.
    nonisolated static func keeps(_ step: Int, mask: Int) -> Bool { mask == 0 || mask & (1 << step) != 0 }

    /// The mask with one step switched. Switching from "all kept" keeps all but that one; keeping every step again is 0.
    nonisolated static func toggled(_ step: Int, mask: Int, count: Int) -> Int {
        let all = (1 << count) - 1
        let current = mask == 0 ? all : mask & all
        let next = current ^ (1 << step)
        return next == all ? 0 : next
    }

    /// OKLCh hue (degrees) to the colour wheel SwiftUI draws, near enough for a chip.
    nonisolated static func screenHue(_ okHue: Double) -> Double {
        ((okHue - 29 + 360).truncatingRemainder(dividingBy: 360)) / 360
    }

    /// The chart range nearest a hue: "Red", "Blue"…
    nonisolated static func rangeName(hue: Double) -> String {
        CustomRecipe.ranges.min { abs(angle($0.hue, hue)) < abs(angle($1.hue, hue)) }?.name ?? "Range"
    }

    private nonisolated static func angle(_ a: Double, _ b: Double) -> Double {
        let d = (a - b).truncatingRemainder(dividingBy: 360)
        return d > 180 ? d - 360 : (d < -180 ? d + 360 : d)
    }

    private func toggle(_ title: String, _ path: WritableKeyPath<CameraLUTRecipe, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { recipe[keyPath: path] }, set: { recipe[keyPath: path] = $0; onChange() }))
            .font(.system(.footnote, design: .rounded))
            .frame(minHeight: 44)
    }

    private func row(_ title: String, _ path: WritableKeyPath<CameraLUTRecipe, Double>, _ range: ClosedRange<Double>, _ neutral: Double,
                     step: Double? = nil) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
            Slider(value: Binding(get: { recipe[keyPath: path] },
                                  set: { value in recipe[keyPath: path] = step.map { (value / $0).rounded() * $0 } ?? value; onChange() }),
                   in: range)
                .accessibilityLabel(title)
            Text(verbatim: step != nil ? String(format: "%.0f", recipe[keyPath: path])
                 : String(format: "%+.0f", (recipe[keyPath: path] - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}

/// What a cube cannot carry, for this look alone: darker corners, the two glows, paper, local tone, a glow on faces and a
/// drawing style.
/// A look made from a bundled one starts with that look's own (Miami's bloom, Brussels's comic style).
struct FinishControls: View {
    @Binding var finish: UserFinish

    var body: some View {
        DisclosureGroup("Finish") {
            VStack(spacing: 2) {
                row("Vignette", \.vignette, id: "vignette")
                row("Bloom", \.bloom, id: "bloom")
                row("Halation", \.halation, id: "halation")
                row("Paper", \.paper, id: "paper")
                row("Local tone", \.localTone, id: "localTone")
                row("Face glow", \.faceGlow, id: "faceGlow")
                HStack(spacing: 10) {
                    Text("Style").font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
                    Picker("Style", selection: styleChoice) {
                        Text("None").tag("none")
                        if UserFinish.styleID(of: finish.style) == nil, finish.style != nil { Text("Custom").tag("custom") }
                        ForEach(UserFinish.styles, id: \.id) { Text($0.title).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("bokki.filter.finish.style")
                }
                .frame(minHeight: 44)
                if finish.style?.isPhotoOnly == true {
                    Text("Old print is for photos. Videos get the look without it.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if finish.style != nil { StyleDetails(style: styleValues) }
            }
        }
        .font(.system(.subheadline, design: .rounded))
    }

    private var styleChoice: Binding<String> {
        Binding(get: { finish.style == nil ? "none" : UserFinish.styleID(of: finish.style) ?? "custom" },
                set: { id in
                    if id == "none" { finish.style = nil }
                    else if let preset = UserFinish.styles.first(where: { $0.id == id })?.preset { finish.style = preset }
                })
    }

    private var styleValues: Binding<CameraLUTStylize> {
        Binding(get: { finish.style ?? CameraLUTStylize() }, set: { finish.style = UserFinish.clean($0) })
    }

    private func row(_ title: String, _ path: WritableKeyPath<UserFinish, Double>, id: String) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
            Slider(value: Binding(get: { finish[keyPath: path] }, set: { finish[keyPath: path] = $0 }), in: UserFinish.range)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.finish.\(id)")
            Text(verbatim: String(format: "%.0f", finish[keyPath: path] * 100))
                .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}

/// The values of the chosen drawing style, in groups, from the style's own start. Each slider covers the engine's range
/// (`CameraLUTStylize.ranges`, the market's too) and shows its place in it, 0…100; steps and points move in whole numbers.
struct StyleDetails: View {
    @Binding var style: CameraLUTStylize

    private struct Item: Identifiable {
        let id: String
        let title: String
        let path: WritableKeyPath<CameraLUTStylize, Double>
        var whole = false
    }

    private static let groups: [(title: String, items: [Item])] = [
        ("Smooth", [Item(id: "radius", title: "Reach", path: \.radius), Item(id: "sharpness", title: "Edge keeping", path: \.sharpness)]),
        ("Fill", [Item(id: "lightnessSteps", title: "Light steps", path: \.lightnessSteps, whole: true),
                  Item(id: "chromaStep", title: "Colour step", path: \.chromaStep),
                  Item(id: "huePoints", title: "Hue points", path: \.huePoints, whole: true),
                  Item(id: "softness", title: "Step softness", path: \.softness),
                  Item(id: "chroma", title: "Colour", path: \.chroma), Item(id: "lift", title: "Lift darks", path: \.lift)]),
        ("Lines", [Item(id: "ink", title: "Ink", path: \.ink), Item(id: "inkDarkness", title: "Ink darkness", path: \.inkDarkness),
                   Item(id: "inkWidth", title: "Ink width", path: \.inkWidth), Item(id: "inkLow", title: "Ink from", path: \.inkLow),
                   Item(id: "inkHigh", title: "Ink to", path: \.inkHigh), Item(id: "hatch", title: "Hatching", path: \.hatch),
                   Item(id: "hatchPeriod", title: "Hatch spacing", path: \.hatchPeriod),
                   Item(id: "pooling", title: "Edge shade", path: \.pooling), Item(id: "poolingWidth", title: "Shade width", path: \.poolingWidth),
                   Item(id: "rim", title: "Edge light", path: \.rim)]),
        ("Paper", [Item(id: "paperWhite", title: "Bare paper", path: \.paperWhite), Item(id: "impasto", title: "Relief", path: \.impasto),
                   Item(id: "granulation", title: "Pigment", path: \.granulation), Item(id: "bleed", title: "Bleed", path: \.bleed),
                   Item(id: "halftone", title: "Dots", path: \.halftone), Item(id: "halftonePeriod", title: "Dot spacing", path: \.halftonePeriod),
                   Item(id: "print", title: "Worn frame", path: \.print)]),
        ("Keep", [Item(id: "skinKeep", title: "Skin", path: \.skinKeep), Item(id: "skyKeep", title: "Sky", path: \.skyKeep),
                  Item(id: "primaries", title: "Primaries", path: \.primaries)]),
        ("Develop", [Item(id: "grain", title: "Grain", path: \.grain), Item(id: "colourNoise", title: "Colour noise", path: \.colourNoise),
                     Item(id: "sharpen", title: "Sharpen", path: \.sharpen)]),
    ]

    var body: some View {
        DisclosureGroup("Style details") {
            VStack(spacing: 2) {
                ForEach(Self.groups, id: \.title) { group in
                    Text(group.title).font(.system(.caption, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    if group.title == "Smooth" {
                        Toggle("Brush strokes", isOn: $style.strokes)
                            .font(.system(.footnote, design: .rounded)).frame(minHeight: 44)
                            .accessibilityIdentifier("bokki.filter.finish.style.strokes")
                    }
                    ForEach(group.items) { row($0) }
                }
            }
        }
        .font(.system(.subheadline, design: .rounded))
        .accessibilityIdentifier("bokki.filter.finish.styleDetails")
    }

    private func row(_ item: Item) -> some View {
        let range = CameraLUTStylize.ranges[item.id] ?? 0...1
        let value = Binding(get: { style[keyPath: item.path] }, set: { style[keyPath: item.path] = item.whole ? $0.rounded() : $0 })
        let place = (style[keyPath: item.path] - range.lowerBound) / (range.upperBound - range.lowerBound)
        return HStack(spacing: 10) {
            Text(item.title).font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
            if item.whole {
                Slider(value: value, in: range, step: 1).accessibilityLabel(item.title)
                    .accessibilityIdentifier("bokki.filter.finish.style.\(item.id)")
                Text(verbatim: String(format: "%.0f", style[keyPath: item.path]))
                    .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
            } else {
                Slider(value: value, in: range).accessibilityLabel(item.title)
                    .accessibilityIdentifier("bokki.filter.finish.style.\(item.id)")
                Text(verbatim: String(format: "%.0f", place * 100))
                    .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
            }
        }
        .frame(minHeight: 36)
    }
}

/// The colour editor's picture: the look as the changes make it. Hold to see it as it came.
struct TuningPreview: View {
    let model: EditorModel

    var body: some View {
        let shown = model.comparing ? model.original : (model.graded ?? model.original)
        ZStack {
            if let player = model.player {
                VideoSurface(player: player, firstFrame: model.firstFrame).allowsHitTesting(false)
            } else if let shown {
                Image(uiImage: shown).resizable().scaledToFit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            Text(model.comparing ? "Before" : "After")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(.black.opacity(0.45)))
                .padding(8)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.12, perform: {}, onPressingChanged: { model.pressChanged($0) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Picture")
        .accessibilityAction(named: model.comparing ? "Show with look" : "Show as it came") { model.comparing.toggle() }
        .accessibilityIdentifier("bokki.filter.color.preview")
    }
}
