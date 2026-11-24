import CameraLUTRender
import SwiftUI

/// Which looks are PRO: the ones a plain `.cube` file cannot make. A look that is only a table is free; one that is a formula,
/// a finish (vignette, glow, paper, stylize) or the custom slot belongs to PRO. Of the person's custom looks (made here or
/// brought from the Filter Market) the free version keeps one, the oldest brought from the Filter Market (`UserLooks.keptFreeIDs`),
/// whatever it stands on; every other custom look, and every one made here, is PRO (대표 2026-11-22).
enum ProLooks {
    static func isPro(_ look: FilterLook) -> Bool { isPro(identifier: look.id) }

    /// FREE1120 (대표 2026-11-20): one look of each group free besides the plain tables, so the free version has a look of
    /// every kind: Rome (Warm), Los Angeles (Cinematic), Maldives (Cool), Berlin (Mono), Singapore (Art), Porto (Styles).
    /// Clean already has two free.
    /// FREE20 (대표 2026-11-21): at least a fifth of each group free, rounded up — Miami and Prague (Cinematic), Nice (Cool),
    /// Brussels and Rio (Styles) join them, the first ones of their group.
    static let alsoFree: Set<String> = [
        "shotguide-golden_years_film", "shotguide-hero_cinema", "shotguide-maldives_vivid",
        "shotguide-berlin_gray", "shotguide-singapore_neon", "shotguide-porto_film",
        "shotguide-miami_neon", "shotguide-prague_dusk", "shotguide-nice_azure",
        "shotguide-brussels_comic", "shotguide-rio_animation",
    ]

    /// How many looks of a group of `count` are free at least: a fifth, rounded up.
    static func freeShare(of count: Int) -> Int { (count + 4) / 5 }

    static func isPro(identifier id: String) -> Bool {
        if id == plainLook.id { return false }
        // Opened for good with Filter Market points.
        if MarketUnlocks.contains(id) { return false }
        if CameraLUTRecipe.baseIdentifier(id) == CameraLUTRecipe.customIdentifier { return true }
        if UserLooks.isNamedCustom(id) {
            // The one the free version keeps (brought from the Filter Market): free, even on a PRO look. Every other one is PRO.
            return !UserLooks.keptFreeIDs.contains(id)
        }
        guard id.hasPrefix("shotguide-") else { return false }
        if alsoFree.contains(id) { return false }
        if CameraLUTRecipe.recipe(forIdentifier: id) != nil { return true }
        if let finish = CameraLUTFinish.finish(forIdentifier: id), !finish.isEmpty { return true }
        return false
    }
}

/// PRO looks opened for good with Filter Market points (200 each). The server's record is the one that counts; this copy is
/// what it said last (`GET /v1/me`), so the looks stay open offline.
enum MarketUnlocks {
    nonisolated(unsafe) static var defaults: UserDefaults = .standard
    private static let key = "bokki.filter.market.unlocks"

    static func contains(_ id: String) -> Bool { (defaults.stringArray(forKey: key) ?? []).contains(id) }

    static func set(_ ids: [String]) {
        defaults.set(ids.filter { $0.hasPrefix("shotguide-") && $0.count < 80 }, forKey: key)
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
