import CameraLUTRender
import SwiftUI

/// Sky, pink and yellow pastels, with a soft ink for reading. Each look is a station on a line.
enum Style {
    static let ink = Color(red: 0.17, green: 0.22, blue: 0.35)
    static let faded = ink.opacity(0.62)
    static let track = ink.opacity(0.16)
    static let sky = Color(red: 0.74, green: 0.89, blue: 0.98)
    static let pink = Color(red: 0.99, green: 0.82, blue: 0.87)
    static let yellow = Color(red: 1, green: 0.94, blue: 0.70)
    static let rose = Color(red: 0.96, green: 0.60, blue: 0.72)
    /// The first screen, in full colour.
    static let dawn = LinearGradient(colors: [sky, pink, yellow], startPoint: .top, endPoint: .bottom)
    /// Behind a picture, too pale to pull on the colours being judged.
    static let paper = LinearGradient(colors: [sky.opacity(0.28), pink.opacity(0.2), yellow.opacity(0.28)],
                                      startPoint: .top, endPoint: .bottom)
    static func mono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }
}

/// Text in the panels under the picture (light effects, Cutout, Filter), which follows the person's text size up to a cap:
/// the panels keep their height under the picture and scroll, so the accessibility sizes stop at xxxLarge (2026-11-29).
enum PanelType {
    /// The body size of each Dynamic Type step, in points (Apple's table); Large, the default, is 17.
    nonisolated static func bodySize(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: 14
        case .small: 15
        case .medium: 16
        case .large: 17
        case .xLarge: 19
        case .xxLarge: 21
        case .xxxLarge: 23
        case .accessibility1: 28
        case .accessibility2: 33
        case .accessibility3: 40
        case .accessibility4: 47
        case .accessibility5: 53
        @unknown default: 17
        }
    }

    /// The largest growth: xxxLarge's.
    nonisolated static let cap: CGFloat = 23.0 / 17.0
    /// Name and value columns grow less, so the sliders between them keep room on a phone.
    nonisolated static let columnCap: CGFloat = 1.2

    /// How much bigger than at Large the panel's text is drawn: 1 at Large, smaller below it, at most `cap`.
    nonisolated static func scale(_ size: DynamicTypeSize) -> CGFloat { min(bodySize(size) / 17, cap) }

    /// A column or row measure at this text size, grown at most by `columnCap`.
    nonisolated static func column(_ base: CGFloat, _ size: DynamicTypeSize) -> CGFloat { (base * min(scale(size), columnCap)).rounded() }

    static func font(_ base: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .rounded, _ size: DynamicTypeSize) -> Font {
        .system(size: (base * scale(size)).rounded(), weight: weight, design: design)
    }

    static func mono(_ base: CGFloat, _ size: DynamicTypeSize) -> Font { font(base, design: .monospaced, size) }
}

/// The logo: three soft lenses overlapping. The app icon draws the same three circles.
struct BokkiMark: View {
    var size: CGFloat

    var body: some View {
        let k = size / 674
        ZStack(alignment: .topLeading) {
            lens(Color(red: 0.63, green: 0.84, blue: 0.97), x: 0, y: 0, k)
            lens(Color(red: 0.98, green: 0.73, blue: 0.82), x: 222, y: 0, k)
            lens(Color(red: 1, green: 0.89, blue: 0.54), x: 111, y: 202, k)
        }
        .compositingGroup()
        .frame(width: size, height: size, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func lens(_ color: Color, x: CGFloat, y: CGFloat, _ k: CGFloat) -> some View {
        Circle().fill(color).opacity(0.82).frame(width: 452 * k, height: 452 * k).offset(x: x * k, y: y * k)
    }
}

/// A picture that fills the room it is given and takes no more of it. `scaledToFill()` on its own reports the picture's
/// overflowing size, so a wide picture pushed the screen around it past both edges. What is cut off takes no taps.
struct FilledImage: View {
    let image: UIImage

    var body: some View {
        Color.clear
            .overlay { Image(uiImage: image).resizable().scaledToFill().allowsHitTesting(false) }
            .clipped()
            .contentShape(Rectangle())
    }
}

/// A touch area at least 44 x 44 points around a smaller view, without changing the view's own size or the layout.
struct MinimumHitShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -max(0, (44 - rect.width) / 2), dy: -max(0, (44 - rect.height) / 2)))
    }
}
