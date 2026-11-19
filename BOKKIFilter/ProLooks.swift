import CameraLUTRender
import SwiftUI

/// Which looks are PRO: the ones a plain `.cube` file cannot make. A look that is only a table is free; one that is a formula,
/// a finish (vignette, glow, paper, stylize) or the custom slot belongs to PRO.
enum ProLooks {
    static func isPro(_ look: FilterLook) -> Bool { isPro(identifier: look.id) }

    static func isPro(identifier id: String) -> Bool {
        if id == plainLook.id { return false }
        if CameraLUTRecipe.baseIdentifier(id) == CameraLUTRecipe.customIdentifier { return true }
        guard id.hasPrefix("shotguide-") else { return false }
        if CameraLUTRecipe.recipe(forIdentifier: id) != nil { return true }
        if let finish = CameraLUTFinish.finish(forIdentifier: id), !finish.isEmpty { return true }
        return false
    }
}

/// The small PRO mark by a look's name.
struct ProBadge: View {
    let size: CGFloat

    var body: some View {
        Text("PRO")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(Style.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size * 0.42).padding(.vertical, size * 0.12)
            .background(Capsule().fill(Style.yellow))
            .accessibilityLabel("Pro look")
    }
}
