import CameraLUTRender
import SwiftUI

/// The light effects of a photo, in three tabs: Light (trails, stars, sun rays, a lens flare, glitter), Lens (bokeh, prism, glow,
/// haze) and Film (a light leak, dust and scratches, a date stamp). The panel takes the place of the graphs and the looks under the
/// picture, so the picture stays where it is and every change shows on it at once (대표 2026-11-22). The tabs are chosen by tap or by a
/// swipe along the panel. Each effect is switched on with its own toggle and starts from the engine's defaults.
struct LightPanel: View {
    @Bindable var model: EditorModel
    @State private var group = Group.light
    /// The one effect whose controls are open; the others that are on fold to one line (대표 2026-11-22).
    @State private var open: String?

    /// Four tabs, so the panel stays short: the part the effects can lie on (the cut-out's own tools, 대표 2026-11-26), what the
    /// lights do, what the lens does, what is on the film.
    enum Group: String, CaseIterable {
        case pick = "Pick", light = "Light", lens = "Lens", film = "Film"
    }

    /// A movie has the blur alone, drawn on every frame; the other effects are for photos.
    private var isMovie: Bool { model.video != nil }

    var body: some View {
        VStack(spacing: 6) {
            // One low line: Reset, the tabs, Done.
            HStack(spacing: 10) {
                Button("Reset") {
                    // A movie has the blur alone: the other effects belong to a photo and stay as they are.
                    if isMovie { model.light.blur = nil } else { model.light = .off }
                    open = nil
                }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .disabled(model.lightIsEmpty)
                    .accessibilityIdentifier("bokki.filter.light.reset")
                if isMovie {
                    Text("Blur").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Style.ink)
                        .frame(maxWidth: .infinity)
                } else {
                    Picker("Group", selection: $group) {
                        ForEach(Group.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("bokki.filter.light.group")
                }
                Button("Done") { model.showsLight = false }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("bokki.filter.light.done")
            }
            .font(.system(size: 15, design: .rounded))
            .buttonStyle(.plain)
            .foregroundStyle(Style.rose)
            .padding(.horizontal, 20)
            if isMovie {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) { blur }
                        .padding(.horizontal, 20).padding(.bottom, 28)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
            // A swipe along the panel turns to the next tab; the page of the tab scrolls up and down on its own.
            TabView(selection: $group) {
                ForEach(Group.allCases, id: \.self) { g in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) { effects(g) }
                            .padding(.horizontal, 20).padding(.bottom, 28)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(g)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // The last card fades out at the bottom instead of being cut off.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22)
                }
            }
            }
        }
        .padding(.top, 4)
        .onAppear {
            if isMovie, model.light.blur != nil { open = "blur" }
            picking(group == .pick)
        }
        .onChange(of: group) { picking(group == .pick) }
        .onChange(of: model.cutoutDesk.adjusting) { if group == .pick { model.dragging = model.cutoutDesk.adjusting } }
        .onDisappear {
            model.dragging = false
            model.cutoutDesk.picksOnPicture = false
            model.cutoutDesk.adjusting = false
        }
    }

    /// The Pick tab takes the picture's touches while it is open (photos only).
    private func picking(_ on: Bool) {
        let on = on && !isMovie
        if on { model.prepareLightPick() }
        model.cutoutDesk.picksOnPicture = on
    }

    @ViewBuilder
    private func effects(_ g: Group) -> some View {
        switch g {
        case .pick:
            Text("Choose a part on the picture. Then each effect can lie on it or on everything else.")
                .font(.system(.footnote, design: .rounded)).foregroundStyle(Style.faded)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
            CutoutToolControls(model: model, id: "bokki.filter.light.pick")
        case .light:
            trail
            star
            sunRays
            flare
            glitter
        case .lens:
            blur
            bokeh
            prism
            glow
            haze
        case .film:
            leak
            damage
            dateStamp
        }
    }

    // MARK: Trail

    private var trail: some View {
        section("Trails", isOn: toggle(\.streak, CameraLightStreak.default), id: "trails", place: .streak) {
            if model.light.streak != nil {
                field(\.streak, \.angleDegrees, "Angle", 0...360, id: "trails.angle", unit: "°")
                field(\.streak, \.length, "Length", 0...CameraLightStreak.maximumLength, id: "trails.length")
                field(\.streak, \.intensity, "Intensity", 0...1, id: "trails.intensity")
                colour(\.streak, tint: \.tint, hue: \.hue, id: "trails")
            }
        }
    }

    // MARK: Star

    private var star: some View {
        section("Stars", isOn: toggle(\.star, CameraStarlight.default), id: "stars", place: .star) {
            if let star = model.light.star {
                Picker("Rays", selection: Binding(get: { star.points }, set: { model.light.star?.points = $0 })) {
                    ForEach(CameraStarlight.allowedPoints, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.stars.rays")
                field(\.star, \.angleDegrees, "Angle", 0...360, id: "stars.angle", unit: "°")
                field(\.star, \.length, "Length", 0...CameraStarlight.maximumLength, id: "stars.length")
                field(\.star, \.intensity, "Intensity", 0...1, id: "stars.intensity")
                colour(\.star, tint: \.tint, hue: \.hue, id: "stars")
            }
        }
    }

    // MARK: Sun rays

    private var sunRays: some View {
        section("Sun rays", isOn: toggle(\.sunRays, CameraSunRays.default), id: "sunrays", place: .sunRays) {
            if model.light.sunRays != nil {
                position(\.sunRays, center: model.light.sunRays?.center, id: "sunrays") { $0.center = $1 }
                field(\.sunRays, \.length, "Length", CameraSunRays.ranges["length"], id: "sunrays.length")
                field(\.sunRays, \.rays, "Rays", CameraSunRays.ranges["rays"], id: "sunrays.rays")
                field(\.sunRays, \.warmth, "Warmth", CameraSunRays.ranges["warmth"], id: "sunrays.warmth")
                field(\.sunRays, \.intensity, "Intensity", CameraSunRays.ranges["intensity"], id: "sunrays.intensity")
            }
        }
    }

    // MARK: Flare

    private var flare: some View {
        section("Lens flare", isOn: toggle(\.flare, CameraLensFlare.default), id: "flare", place: .flare) {
            if let flare = model.light.flare {
                position(\.flare, center: flare.center, id: "flare") { $0.center = $1 }
                let ghosts = CameraLensFlare.ranges["ghosts"] ?? 0...8
                slider("Ghosts", value: Double(flare.ghosts), range: ghosts, id: "flare.ghosts", count: true) { v in
                    model.light.flare?.ghosts = Int(v.rounded())
                }
                field(\.flare, \.spread, "Spread", CameraLensFlare.ranges["spread"], id: "flare.spread")
                field(\.flare, \.shape, "Round to hexagon", CameraLensFlare.ranges["shape"], id: "flare.shape")
                field(\.flare, \.halo, "Halo", CameraLensFlare.ranges["halo"], id: "flare.halo")
                field(\.flare, \.tint, "Cool to warm", CameraLensFlare.ranges["tint"], id: "flare.tint")
                field(\.flare, \.intensity, "Intensity", CameraLensFlare.ranges["intensity"], id: "flare.intensity")
            }
        }
    }

    // MARK: Blur

    /// Blur in two layers (대표 2026-11-24): the part chosen with the Lasso or the other cut-out tools, and everything else. With
    /// nothing chosen the only layer is the whole picture. Each layer has its own kind and strength.
    private var blur: some View {
        section("Blur", isOn: Binding(get: { model.light.blur != nil }, set: { model.light.blur = $0 ? .default : nil }), id: "blur") {
            if let blur = model.light.blur {
                // A photo's second layer is what the Lasso chose; a movie's is the people, found in every frame.
                let chosen = isMovie ? blur.separatesPeople : model.activeCutout != nil
                blurPart(chosen ? "Everything else" : "Whole picture", \.rest, id: "rest")
                if isMovie {
                    HStack {
                        Text("Separate people").font(Self.labelFont).foregroundStyle(Style.ink)
                        Spacer()
                        Toggle("Separate people", isOn: Binding(get: { blur.separatesPeople }, set: { model.light.blur?.separatesPeople = $0 }))
                            .labelsHidden()
                            .tint(Style.rose)
                            .accessibilityLabel("Separate people")
                            .accessibilityIdentifier("bokki.filter.light.blur.people")
                    }
                    .frame(minHeight: 44)
                    if chosen { blurPart("People", \.selected, id: "selected") }
                    Text("Blur makes saving a movie slower.")
                        .font(Self.noteFont).foregroundStyle(Style.faded)
                        .accessibilityIdentifier("bokki.filter.light.blur.slower")
                } else if chosen {
                    blurPart("Chosen part", \.selected, id: "selected")
                } else {
                    Text("Choose a part with the Lasso to blur it apart.")
                        .font(Self.noteFont).foregroundStyle(Style.faded)
                        .accessibilityIdentifier("bokki.filter.light.blur.note")
                }
            }
        }
    }

    private func blurPart(_ title: String, _ path: WritableKeyPath<LayerBlur, PartBlur?>, id: String) -> some View {
        let part = model.light.blur?[keyPath: path]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Self.labelFont).foregroundStyle(Style.ink)
                Spacer()
                Toggle(title, isOn: Binding(get: { part != nil }, set: { on in
                    model.light.blur?[keyPath: path] = on ? .default : nil
                }))
                .labelsHidden()
                .tint(Style.rose)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.light.blur.\(id)")
            }
            .frame(minHeight: 44)
            if let part {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(isMovie ? BlurKind.videoKinds : BlurKind.allCases, id: \.self) { kind in
                            let on = (isMovie && !part.kind.isForVideo ? BlurKind.gaussian : part.kind) == kind
                            Button { model.light.blur?[keyPath: path]?.kind = kind } label: {
                                Text(kind.title).font(Self.buttonFont)
                                    .foregroundStyle(on ? Color.white : Style.ink)
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(on ? Style.rose : Color.black.opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("bokki.filter.light.blur.\(id).\(kind.rawValue)")
                        }
                    }
                }
                slider("Strength", value: part.strength, range: PartBlur.strengthRange, id: "blur.\(id).strength") { v in
                    model.light.blur?[keyPath: path]?.strength = v
                }
                if part.kind == .motion {
                    slider("Direction", value: part.angle, range: PartBlur.angleRange, id: "blur.\(id).angle", unit: "°") { v in
                        model.light.blur?[keyPath: path]?.angle = v
                    }
                }
            }
        }
    }

    // MARK: Bokeh

    private static let shapeTitles: [CameraBokeh.Shape: String] = [.circle: "Circle", .hexagon: "Hexagon", .heart: "Heart", .star: "Star"]

    private var bokeh: some View {
        section("Bokeh", isOn: toggle(\.bokeh, CameraBokeh.default), id: "bokeh", place: .bokeh) {
            if let bokeh = model.light.bokeh {
                Picker("Shape", selection: Binding(get: { bokeh.shape }, set: { model.light.bokeh?.shape = $0 })) {
                    ForEach(CameraBokeh.Shape.allCases, id: \.self) { Text(Self.shapeTitles[$0] ?? $0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.bokeh.shape")
                field(\.bokeh, \.size, "Size", CameraBokeh.ranges["size"], id: "bokeh.size")
                field(\.bokeh, \.threshold, "From brightness", CameraBokeh.ranges["threshold"], id: "bokeh.threshold")
                field(\.bokeh, \.intensity, "Intensity", CameraBokeh.ranges["intensity"], id: "bokeh.intensity")
                // The background blur needs a chosen part to keep sharp.
                field(\.bokeh, \.backgroundBlur, "Background blur", CameraBokeh.ranges["backgroundBlur"], id: "bokeh.blur")
                    .disabled(model.activeCutout == nil)
                    .opacity(model.activeCutout == nil ? 0.45 : 1)
                if model.activeCutout == nil {
                    Text("Cut out a subject first (the lasso) to blur only the background.")
                        .font(Self.noteFont).foregroundStyle(Style.faded)
                        .accessibilityIdentifier("bokki.filter.light.bokeh.needsCutout")
                }
            }
        }
    }

    // MARK: Light leak

    private var leak: some View {
        section("Light leak", isOn: toggle(\.leak, CameraLightLeak.default), id: "leak", place: .leak) {
            if model.light.leak != nil {
                field(\.leak, \.edge, "Where", CameraLightLeak.ranges["edge"], id: "leak.edge")
                field(\.leak, \.size, "Size", CameraLightLeak.ranges["size"], id: "leak.size")
                field(\.leak, \.hue, "Colour", CameraLightLeak.ranges["hue"], id: "leak.hue")
                field(\.leak, \.intensity, "Intensity", CameraLightLeak.ranges["intensity"], id: "leak.intensity")
                Button {
                    model.light.leak?.seed = Int.random(in: 1...9_999)
                } label: {
                    Label("Another shape", systemImage: "shuffle").font(Self.buttonFont)
                        .frame(minHeight: 44)
                }
                .tint(Style.rose)
                .accessibilityIdentifier("bokki.filter.light.leak.shuffle")
            }
        }
    }

    // MARK: Glitter

    private var glitter: some View {
        section("Glitter", isOn: toggle(\.glitter, CameraGlitter.default), id: "glitter", place: .glitter) {
            if let glitter = model.light.glitter {
                Picker("Rays", selection: Binding(get: { glitter.points }, set: { model.light.glitter?.points = $0 })) {
                    ForEach(CameraGlitter.allowedPoints, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.glitter.rays")
                field(\.glitter, \.density, "Amount", CameraGlitter.ranges["density"], id: "glitter.density")
                field(\.glitter, \.size, "Size", CameraGlitter.ranges["size"], id: "glitter.size")
                field(\.glitter, \.threshold, "From brightness", CameraGlitter.ranges["threshold"], id: "glitter.threshold")
                field(\.glitter, \.intensity, "Intensity", CameraGlitter.ranges["intensity"], id: "glitter.intensity")
                shuffle(id: "glitter") { model.light.glitter?.seed = $0 }
            }
        }
    }

    // MARK: Prism

    private var prism: some View {
        section("Prism", isOn: toggle(\.prism, CameraPrism.default), id: "prism", place: .prism) {
            if model.light.prism != nil {
                field(\.prism, \.split, "Split", CameraPrism.ranges["split"], id: "prism.split")
                field(\.prism, \.angle, "Direction", CameraPrism.ranges["angle"], id: "prism.angle", unit: "°")
                field(\.prism, \.fringe, "Edge fringe", CameraPrism.ranges["fringe"], id: "prism.fringe")
                field(\.prism, \.intensity, "Intensity", CameraPrism.ranges["intensity"], id: "prism.intensity")
            }
        }
    }

    // MARK: Glow

    private var glow: some View {
        section("Glow", isOn: toggle(\.glow, CameraGlow.default), id: "glow", place: .glow) {
            if let glow = model.light.glow {
                Picker("Kind", selection: Binding(get: { glow.mode }, set: { model.light.glow?.mode = $0 })) {
                    Text("Diffusion").tag(CameraGlowMode.diffusion)
                    Text("Dreamy").tag(CameraGlowMode.orton)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.glow.mode")
                field(\.glow, \.radius, "Spread", CameraGlow.ranges["radius"], id: "glow.radius")
                if glow.mode == .diffusion {
                    field(\.glow, \.threshold, "From brightness", CameraGlow.ranges["threshold"], id: "glow.threshold")
                }
                field(\.glow, \.warmth, "Warmth", CameraGlow.ranges["warmth"], id: "glow.warmth")
                field(\.glow, \.intensity, "Intensity", CameraGlow.ranges["intensity"], id: "glow.intensity")
            }
        }
    }

    // MARK: Haze

    private var haze: some View {
        section("Haze", isOn: toggle(\.haze, CameraHaze.default), id: "haze", place: .haze) {
            if model.light.haze != nil {
                field(\.haze, \.amount, "Amount", CameraHaze.ranges["amount"], id: "haze.amount")
                field(\.haze, \.colour, "Blue to warm", CameraHaze.ranges["colour"], id: "haze.colour")
                field(\.haze, \.gradient, "Thicker at the top", CameraHaze.ranges["gradient"], id: "haze.gradient")
                field(\.haze, \.softness, "Softness", CameraHaze.ranges["softness"], id: "haze.softness")
                if model.activeCutout != nil {
                    Text("The cut-out part stays clear.")
                        .font(Self.noteFont).foregroundStyle(Style.faded)
                }
            }
        }
    }

    // MARK: Dust and scratches

    private var damage: some View {
        section("Dust and scratches", isOn: toggle(\.damage, CameraFilmDamage.default), id: "damage", place: .damage) {
            if model.light.damage != nil {
                field(\.damage, \.dust, "Dust", CameraFilmDamage.ranges["dust"], id: "damage.dust")
                field(\.damage, \.scratches, "Scratches", CameraFilmDamage.ranges["scratches"], id: "damage.scratches")
                field(\.damage, \.hairs, "Hairs", CameraFilmDamage.ranges["hairs"], id: "damage.hairs")
                field(\.damage, \.dark, "White to black", CameraFilmDamage.ranges["dark"], id: "damage.dark")
                shuffle(id: "damage") { model.light.damage?.seed = $0 }
            }
        }
    }

    // MARK: Date stamp

    private static let formatTitles: [CameraDateStampFormat: String] = [.yyMMdd: "260521", .apostropheYearFirst: "'26 05 21",
                                                                         .apostropheYearLast: "05 21 '26"]
    private static let cornerTitles: [CameraDateStampCorner: String] = [.topLeft: "Top left", .topRight: "Top right",
                                                                         .bottomLeft: "Bottom left", .bottomRight: "Bottom right"]
    private static let colourTitles: [CameraDateStampColour: String] = [.orange: "Orange", .red: "Red", .yellow: "Yellow"]

    private var dateStamp: some View {
        section("Date stamp", isOn: toggle(\.dateStamp, CameraDateStamp.default), id: "date") {
            if let stamp = model.light.dateStamp {
                Picker("Format", selection: Binding(get: { stamp.format }, set: { model.light.dateStamp?.format = $0 })) {
                    ForEach(CameraDateStampFormat.allCases, id: \.self) { Text(Self.formatTitles[$0] ?? $0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.date.format")
                Picker("Colour", selection: Binding(get: { stamp.colour }, set: { model.light.dateStamp?.colour = $0 })) {
                    ForEach(CameraDateStampColour.allCases, id: \.self) { Text(Self.colourTitles[$0] ?? $0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("bokki.filter.light.date.colour")
                HStack {
                    Text("Corner").font(Self.labelFont).foregroundStyle(Style.faded)
                    Spacer()
                    Picker("Corner", selection: Binding(get: { stamp.corner }, set: { model.light.dateStamp?.corner = $0 })) {
                        ForEach(CameraDateStampCorner.allCases, id: \.self) { Text(Self.cornerTitles[$0] ?? $0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .tint(Style.ink)
                    .accessibilityIdentifier("bokki.filter.light.date.corner")
                }
                .frame(minHeight: 44)
                field(\.dateStamp, \.size, "Size", CameraDateStamp.ranges["size"], id: "date.size")
                field(\.dateStamp, \.glow, "Glow", CameraDateStamp.ranges["glow"], id: "date.glow")
                Text(Self.dateNote(stamp, photo: model.photo))
                    .font(Self.noteFont).foregroundStyle(Style.faded)
                    .accessibilityIdentifier("bokki.filter.light.date.note")
            }
        }
    }

    /// Which day the stamp prints, and where that day comes from.
    static func dateNote(_ stamp: CameraDateStamp, photo: FilterEngine.Photo?) -> String {
        guard let photo else { return "Prints the day each photo was taken." }
        let day = photo.info.stampDate
        let text = stamp.text(for: day.date, timeZone: day.timeZone)
        return StampDate.captured(photo.info.properties) != nil
            ? "Prints \(text), the day it was taken." : "Prints \(text). This photo has no date taken, so it uses the file's date."
    }

    // MARK: Parts

    /// A colour for the light: how much (0 keeps the light's own colour), and which, round the colour wheel.
    @ViewBuilder
    private func colour<E>(_ path: WritableKeyPath<LightEffects, E?>, tint: WritableKeyPath<E, Double>, hue: WritableKeyPath<E, Double>,
                           id: String) -> some View {
        field(path, tint, "Colour", 0...1, id: "\(id).tint")
        if let effect = model.light[keyPath: path], effect[keyPath: tint] > 0.001 {
            VStack(alignment: .leading, spacing: 2) {
                field(path, hue, "Hue", 0...1, id: "\(id).hue")
                LinearGradient(colors: (0...12).map { Self.wheel(Double($0) / 12) },
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 4).clipShape(Capsule())
                    .accessibilityHidden(true)
            }
        }
    }

    /// The engine's paint for a hue (0 blue), for the strip under the Hue slider.
    private static func wheel(_ hue: Double) -> Color {
        let c = CameraLightTrailPlan.tintColor(hue: hue)
        return Color(red: c.r, green: c.g, blue: c.b)
    }

    /// Picks another random pattern (the engine draws the same picture for the same seed).
    private func shuffle(id: String, set: @escaping (Int) -> Void) -> some View {
        Button {
            set(Int.random(in: 1...9_999))
        } label: {
            Label("Another pattern", systemImage: "shuffle").font(Self.buttonFont)
                .frame(minHeight: 44)
        }
        .tint(Style.rose)
        .accessibilityIdentifier("bokki.filter.light.\(id).shuffle")
    }

    /// The switch of an effect: on starts it from the engine's default, off removes it.
    private func toggle<E>(_ path: WritableKeyPath<LightEffects, E?>, _ start: E) -> Binding<Bool> {
        Binding(get: { model.light[keyPath: path] != nil }, set: { model.light[keyPath: path] = $0 ? start : nil })
    }

    /// One number of an effect, in the range the engine gives for it.
    private func field<E>(_ path: WritableKeyPath<LightEffects, E?>, _ value: WritableKeyPath<E, Double>, _ title: String,
                          _ range: ClosedRange<Double>?, id: String, unit: String = "") -> some View {
        let range = range ?? 0...1
        let current = model.light[keyPath: path]?[keyPath: value] ?? range.lowerBound
        return slider(title, value: current, range: range, id: id, unit: unit) { v in model.light[keyPath: path]?[keyPath: value] = v }
    }

    /// Where the light comes from: the brightest place (Auto), or a point set across and down the picture.
    private func position<E>(_ path: WritableKeyPath<LightEffects, E?>, center: CGPoint?, id: String,
                             set: @escaping (inout E, CGPoint?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Position", selection: Binding(get: { center == nil }, set: { auto in
                guard var effect = model.light[keyPath: path] else { return }
                set(&effect, auto ? nil : CGPoint(x: 0.5, y: 0.3))
                model.light[keyPath: path] = effect
            })) {
                Text("Auto").tag(true)
                Text("Set").tag(false)
            }
            .pickerStyle(.segmented)
                .controlSize(.small)
            .padding(.bottom, 4)
            .accessibilityIdentifier("bokki.filter.light.\(id).position")
            if let center {
                slider("Across", value: center.x, range: 0...1, id: "\(id).x") { v in
                    guard var effect = model.light[keyPath: path] else { return }
                    set(&effect, CGPoint(x: v, y: center.y))
                    model.light[keyPath: path] = effect
                }
                slider("Down", value: center.y, range: 0...1, id: "\(id).y") { v in
                    guard var effect = model.light[keyPath: path] else { return }
                    set(&effect, CGPoint(x: center.x, y: v))
                    model.light[keyPath: path] = effect
                }
            }
        }
    }

    /// One effect: its name and switch on a line; when it is on and open, its controls under it. Switching one on opens it and
    /// folds the one that was open; a tap on the name of one that is on opens or folds it.
    private func section<Content: View>(_ title: String, isOn: Binding<Bool>, id: String, place: LightEffects.Effect? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        let expanded = isOn.wrappedValue && open == id
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button {
                    if isOn.wrappedValue { withAnimation(.snappy(duration: 0.2)) { open = expanded ? nil : id } }
                } label: {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(Style.ink)
                        if isOn.wrappedValue {
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Style.faded)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isOn.wrappedValue ? "\(title), \(expanded ? "open" : "folded")" : title)
                .accessibilityIdentifier("bokki.filter.light.\(id).fold")
                Toggle(title, isOn: Binding(get: { isOn.wrappedValue }, set: { on in
                    isOn.wrappedValue = on
                    withAnimation(.snappy(duration: 0.2)) { open = on ? id : (open == id ? nil : open) }
                }))
                .labelsHidden()
                .tint(Style.rose)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.light.\(id)")
            }
            if expanded {
                VStack(alignment: .leading, spacing: 2) {
                    if let place, !isMovie, model.activeCutout != nil { placePicker(place, id: id) }
                    content()
                }
                    .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Where an effect lies once a part is chosen (대표 2026-11-26): the whole picture, the chosen part, or everything else.
    /// The two parts meet along the cut-out's Blend width.
    private func placePicker(_ effect: LightEffects.Effect, id: String) -> some View {
        let current = model.light.place(of: effect)
        // Three equal buttons that always fit the row: each name may take two short lines.
        return HStack(spacing: 6) {
            ForEach(LightEffects.Place.allCases, id: \.self) { place in
                let on = current == place
                Button { model.light.setPlace(place, of: effect) } label: {
                    Text(place.shortTitle).font(Self.buttonFont)
                        .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.white : Style.ink)
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Style.rose : Color.black.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(place.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.light.\(id).place.\(place.rawValue)")
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where")
    }

    /// One number on one row: the name, the slider, the value. The name column has one width so the sliders line up.
    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, id: String, unit: String = "", count: Bool = false,
                        set: @escaping (Double) -> Void) -> some View {
        // SwiftUI calls a Binding's setter on the main actor; the closure is only ever the panel's own.
        nonisolated(unsafe) let setter = set
        return HStack(spacing: 8) {
            Text(title).font(Self.labelFont).foregroundStyle(Style.faded)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 104, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { setter($0) }), in: range, onEditingChanged: { model.dragging = $0 })
                .tint(Style.rose)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.light.\(id)")
            Text(Self.valueText(value, range: range, unit: unit, count: count))
                .font(Style.mono(12)).foregroundStyle(Style.faded)
                .frame(width: 42, alignment: .trailing)
        }
        .frame(height: 28)
    }

    /// One look for every name, note and button in the panel.
    private static let labelFont = Font.system(size: 13, weight: .medium, design: .rounded)
    private static let noteFont = Font.system(size: 12, design: .rounded)
    private static let buttonFont = Font.system(size: 13, weight: .semibold, design: .rounded)

    /// A count as a number, an angle with its unit, a range around zero as -100…+100, anything else as a share of its range.
    static func valueText(_ value: Double, range: ClosedRange<Double>, unit: String, count: Bool) -> String {
        if count { return "\(Int(value.rounded()))" }
        if !unit.isEmpty { return String(format: "%.0f%@", value, unit) }
        if range.lowerBound < 0 { return String(format: "%+.0f", value / max(range.upperBound, -range.lowerBound) * 100) }
        let span = range.upperBound - range.lowerBound
        return String(format: "%.0f%%", span > 0 ? (value - range.lowerBound) / span * 100 : 0)
    }
}
