import CameraLUTRender
import SwiftUI

/// Which looks are PRO: the ones a plain `.cube` file cannot make. A look that is only a table is free (an imported cube too,
/// until it is tuned: `isTunedImport`); one that is a formula,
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
    /// FREE1202 (대표 2026-12-02): on the high-performance phones Mono and Art grow by the formula looks, so their next
    /// look joins too — Dublin (Mono) and Amsterdam (Art) — on every phone.
    /// KR10-1214 (대표 2026-12-14): 7 of the 10 Korean looks are free (Jeonju, Gangneung, Geoje, Suncheon, Mokpo, Chuncheon,
    /// Pohang); Gyeongju, Yeosu and Gunsan stay PRO.
    static let alsoFree: Set<String> = [
        "shotguide-golden_years_film", "shotguide-hero_cinema", "shotguide-maldives_vivid",
        "shotguide-berlin_gray", "shotguide-singapore_neon", "shotguide-porto_film",
        "shotguide-miami_neon", "shotguide-prague_dusk", "shotguide-nice_azure",
        "shotguide-brussels_comic", "shotguide-rio_animation",
        "shotguide-dublin_green", "shotguide-amsterdam_cross",
        "shotguide-jeonju_table", "shotguide-gangneung_airy",
        "shotguide-geoje_warmth", "shotguide-suncheon_sunset",
        "shotguide-mokpo_moonlit",
        "shotguide-chuncheon_calm", "shotguide-pohang_dawn",
    ]

    /// How many looks of a group of `count` are free at least: a fifth, rounded up.
    static func freeShare(of count: Int) -> Int { (count + 4) / 5 }

    static func isPro(identifier id: String) -> Bool {
        if id == plainLook.id { return false }
        // User filters (approved and shipped with the app) are free for everyone (docs/community.md), whatever they stand on.
        if CommunityLooks.isCommunity(id) { return false }
        // A frozen identifier (a take's `<look>@<hash>`) is never freer than the look it came from.
        let base = CameraLUTRecipe.baseIdentifier(id)
        if base != id, isPro(identifier: base) { return true }
        // Opened for good with Filter Market points.
        if MarketUnlocks.contains(id) { return false }
        if CameraLUTRecipe.baseIdentifier(id) == CameraLUTRecipe.customIdentifier { return true }
        if UserLooks.isNamedCustom(id) {
            // The one the free version keeps (brought from the Filter Market): free, even on a PRO look. Every other one is PRO.
            return !UserLooks.keptFreeIDs.contains(id)
        }
        // An imported `.cube` stays free as it came; tuned with the sliders it is more than a table, so PRO (대표 2026-11-28).
        if isTunedImport(id) { return true }
        guard id.hasPrefix("shotguide-") else { return false }
        if alsoFree.contains(id) { return false }
        // A bundled look with two tables divides the photo: more than a plain `.cube` (대표 2026-11-30: Sokcho is PRO).
        if CameraLUTSplit.bundledIdentifiers.contains(id) { return true }
        if CameraLUTRecipe.recipe(forIdentifier: id) != nil { return true }
        if let finish = CameraLUTFinish.finish(forIdentifier: id), !finish.isEmpty { return true }
        return false
    }

    /// An imported cube (`user-<UUID>`, also when frozen for a take) whose recipe the tuning sheet changed.
    static func isTunedImport(_ id: String) -> Bool {
        let base = CameraLUTRecipe.baseIdentifier(id)
        guard base.hasPrefix("user-"), !UserLooks.isNamedCustom(base), !CommunityLooks.isCommunity(base) else { return false }
        guard let recipe = CameraLUTRecipe.recipe(forIdentifier: id) else { return false }
        return !recipe.isIdentity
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
            .font(.system(size: size, weight: .bold, design: .default))
            .tracking(0.4)
            .foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size * 0.48).padding(.vertical, size * 0.16)
            .background(Capsule().fill(Style.ink.opacity(0.84)))
            .accessibilityLabel("Pro look")
    }
}
