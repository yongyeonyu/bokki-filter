import CameraLUTRender
import SwiftUI

/// The light effects of a photo: trails out of the lights, and stars on them. Every change redraws the picture behind.
struct LightSheet: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    trail
                    star
                }
                .padding(20)
            }
            .background(Style.paper)
            .navigationTitle("Light")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("bokki.filter.light.done") }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { model.light = .off }
                        .disabled(model.light.isEmpty)
                        .accessibilityIdentifier("bokki.filter.light.reset")
                }
            }
        }
    }

    // MARK: Trail

    private var trail: some View {
        section("Trails", isOn: Binding(get: { model.light.streak != nil },
                                         set: { model.light.streak = $0 ? CameraLightStreak.default : nil }), id: "trails") {
            if let streak = model.light.streak {
                slider("Angle", value: streak.angleDegrees, range: 0...360, id: "trails.angle", unit: "°") { v in
                    model.light.streak = CameraLightStreak(angleDegrees: v, length: streak.length, intensity: streak.intensity)
                }
                slider("Length", value: streak.length, range: 0...CameraLightStreak.maximumLength, id: "trails.length") { v in
                    model.light.streak = CameraLightStreak(angleDegrees: streak.angleDegrees, length: v, intensity: streak.intensity)
                }
                slider("Intensity", value: streak.intensity, range: 0...1, id: "trails.intensity") { v in
                    model.light.streak = CameraLightStreak(angleDegrees: streak.angleDegrees, length: streak.length, intensity: v)
                }
            }
        }
    }

    // MARK: Star

    private var star: some View {
        section("Stars", isOn: Binding(get: { model.light.star != nil },
                                        set: { model.light.star = $0 ? CameraStarlight.default : nil }), id: "stars") {
            if let star = model.light.star {
                Picker("Rays", selection: Binding(get: { star.points }, set: { p in
                    model.light.star = CameraStarlight(points: p, angleDegrees: star.angleDegrees, length: star.length, intensity: star.intensity)
                })) {
                    ForEach(CameraStarlight.allowedPoints, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bokki.filter.light.stars.rays")
                slider("Angle", value: star.angleDegrees, range: 0...360, id: "stars.angle", unit: "°") { v in
                    model.light.star = CameraStarlight(points: star.points, angleDegrees: v, length: star.length, intensity: star.intensity)
                }
                slider("Length", value: star.length, range: 0...CameraStarlight.maximumLength, id: "stars.length") { v in
                    model.light.star = CameraStarlight(points: star.points, angleDegrees: star.angleDegrees, length: v, intensity: star.intensity)
                }
                slider("Intensity", value: star.intensity, range: 0...1, id: "stars.intensity") { v in
                    model.light.star = CameraStarlight(points: star.points, angleDegrees: star.angleDegrees, length: star.length, intensity: v)
                }
            }
        }
    }

    // MARK: Parts

    private func section<Content: View>(_ title: String, isOn: Binding<Bool>, id: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(title, isOn: isOn)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .tint(Style.rose)
                .accessibilityIdentifier("bokki.filter.light.\(id)")
            content()
        }
        .padding(16)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func slider(_ title: String, value: Double, range: ClosedRange<Double>, id: String, unit: String = "",
                        set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Style.faded)
                Spacer()
                Text(unit.isEmpty ? String(format: "%.0f%%", value / range.upperBound * 100) : String(format: "%.0f%@", value, unit))
                    .font(Style.mono(12)).foregroundStyle(Style.faded)
            }
            Slider(value: Binding(get: { value }, set: set), in: range)
                .tint(Style.rose)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.light.\(id)")
        }
    }
}
