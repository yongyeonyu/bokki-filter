import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// Seeded property tests for the rules the sale depends on: the trial clock, purchase gating, PRO, allowances, names and the
/// Filter Market client. Each one names the bug it keeps fixed or the invariant it checks; a failure names its seed and case.
@MainActor
struct PropertyRulesTests {
    private static let start = Date(timeIntervalSince1970: 1_795_000_000) // late 2026
    private static let day: TimeInterval = 86_400
    private static let tolerance = TimeFloor.tolerance

    // MARK: TimeFloor

    /// Invariant: `advance` returns the latest of the floor, the clock and a fresh trusted time, after a floor more than the
    /// tolerance ahead of the trusted time came down to it; it remembers what it returned. So it is never earlier than the
    /// clock or the trusted time, and never earlier than the floor unless a trusted time lowered it.
    @Test func advanceIsTheLatestOfFloorClockAndTrustedTime() {
        let found = counterexample { g in
            let floorValue: Date? = g.bool() ? g.moment(near: Self.start) : nil
            let now = g.moment(near: Self.start)
            let trusted: Date? = g.bool() ? g.moment(near: Self.start) : nil
            let floor = TimeFloor.memory(floorValue)
            let result = floor.advance(now, trusted: trusted)
            var seen = floorValue
            if let trusted, let current = seen, current > trusted.addingTimeInterval(Self.tolerance) { seen = trusted }
            let expected = max(seen ?? now, now, trusted ?? now)
            guard result == expected, floor.load() == result else {
                return "floor \(String(describing: floorValue)) now \(now) trusted \(String(describing: trusted)) -> \(result), stored \(String(describing: floor.load()))"
            }
            if result < now { return "earlier than the clock: \(now) -> \(result)" }
            if let trusted, result < trusted { return "earlier than the trusted time: \(trusted) -> \(result)" }
            if let floorValue, result < floorValue, trusted == nil { return "below the floor without a trusted time: \(floorValue) -> \(result)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (2462a09, clock rollback extended the trial): without a trusted time the floor only goes forward, whatever
    /// the clock reads (backwards, far future, infinities), and `clockIsSuspect` flags exactly the readings more than the
    /// tolerance behind the latest one seen.
    @Test func withoutATrustedTimeTheFloorNeverMovesBackAndASetBackClockIsSuspect() {
        let found = counterexample { g in
            let initial: Date? = g.bool() ? g.moment(near: Self.start) : nil
            let floor = TimeFloor.memory(initial)
            var latest = initial
            var readings: [Date] = []
            for _ in 0..<g.int(1...12) {
                let clock = g.moment(near: Self.start)
                readings.append(clock)
                let suspect = TimeFloor.clockIsSuspect(clock: clock, floor: floor.load(), trialStart: nil)
                let shouldBe = latest.map { clock.addingTimeInterval(Self.tolerance) < $0 } ?? false
                if suspect != shouldBe { return "readings \(readings): suspect \(suspect), latest \(String(describing: latest))" }
                let result = floor.advance(clock)
                let expected = max(latest ?? clock, clock)
                if result != expected { return "readings \(readings): \(result), expected \(expected)" }
                if let latest, result < latest { return "moved back: readings \(readings)" }
                latest = result
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (found here): a reading that is not a number won every comparison (`>=` is `!<`), so it replaced the floor
    /// and stuck there, ending the trial for good and silencing `clockIsSuspect`. The system clock never reads NaN, so this
    /// was not reachable from it; the guard is cheap. Invariant: such a reading leaves an existing floor as it was.
    @Test func aNaNReadingLeavesAnExistingFloor() {
        let found = counterexample(cases: 500) { g in
            let value = g.moment(near: Self.start)
            guard value.timeIntervalSinceReferenceDate.isFinite else { return nil }
            let floor = TimeFloor.memory(value)
            let result = floor.advance(Date(timeIntervalSinceReferenceDate: .nan))
            return result == value && floor.load() == value ? nil : "floor \(value) -> \(result), stored \(String(describing: floor.load()))"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Access

    /// Invariant (docs/architecture.md 체험과 구매): an unlock beats everything, no start is not started, a running trial ends
    /// exactly seven days after its start whatever the clock says, a suspect clock never gives a trial, and once a trial has
    /// ended at some time it is over at every later time.
    @Test func resolveNeverGivesMoreThanSevenDays() {
        let found = counterexample { g in
            let trialStart: Date? = g.int(0...4) == 0 ? nil : Self.start.addingTimeInterval(g.double(-30 * Self.day...30 * Self.day))
            let unlocked = g.int(0...3) == 0
            let suspect = g.int(0...3) == 0
            let now = g.moment(near: Self.start)
            let access = Access.resolve(trialStartedAt: trialStart, unlocked: unlocked, now: now, clockIsSuspect: suspect)
            let describe = "start \(String(describing: trialStart)) unlocked \(unlocked) suspect \(suspect) now \(now) -> \(access)"
            if unlocked { return access == .unlocked ? nil : describe }
            guard let trialStart else { return access == .notStarted ? nil : describe }
            let end = trialStart.addingTimeInterval(Access.trialLength)
            switch access {
            case .trial(let endsAt):
                if endsAt != end || suspect || !(now < end) { return describe }
            case .expired:
                if !suspect, now < end, now == now { return describe }
            default:
                return describe
            }
            if access == .expired, !suspect {
                let later = now.addingTimeInterval(Double.random(in: 0...(365 * Self.day), using: &g))
                if Access.resolve(trialStartedAt: trialStart, unlocked: false, now: later) != .expired { return "came back at \(later): \(describe)" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (2462a09): setting the clock back, forward or anywhere never brings an ended trial back. Real time moves on;
    /// each decision sees either the honest clock or one someone set, sometimes with a fresh App Store time (the real time).
    /// Once an honest reading or a trusted time has shown the trial over, no later decision gives the trial, and every trial
    /// granted ends exactly seven days after the App Store's start.
    @Test func noClockChangeBringsAnEndedTrialBack() {
        let found = counterexample { g in
            let trialStart = Self.start
            let end = trialStart.addingTimeInterval(Access.trialLength)
            var real = trialStart.addingTimeInterval(Double.random(in: -Self.day...(10 * Self.day), using: &g))
            let floor = TimeFloor.memory(g.bool() ? real.addingTimeInterval(-Double.random(in: 0...Self.day, using: &g)) : nil)
            var knownOver = false
            var steps: [String] = []
            for _ in 0..<g.int(1...20) {
                real = real.addingTimeInterval(Double.random(in: 0...(2 * Self.day), using: &g))
                let honest = g.bool()
                let clock = honest ? real : g.setClock(real: real, trialStart: trialStart)
                let trusted: Date? = g.int(0...3) == 0 ? real : nil
                if (honest || trusted != nil), real >= end { knownOver = true }
                let decision = Access.decide(trialStartedAt: trialStart, unlocked: false, clock: clock, trusted: trusted, floor: floor)
                steps.append("real \(real) clock \(clock) trusted \(trusted != nil) -> \(decision.access)")
                if case .trial(let endsAt) = decision.access {
                    if knownOver { return "trial after it was over: \(steps)" }
                    if endsAt != end { return "trial ends at \(endsAt), not \(end): \(steps)" }
                }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: an honest clock (and any fresh App Store time, which agrees with it) gives the trial for every moment of the
    /// seven days, so the floor never takes days from someone who did not touch the clock.
    @Test func anHonestClockGetsTheWholeTrial() {
        let found = counterexample { g in
            let trialStart = Self.start
            let end = trialStart.addingTimeInterval(Access.trialLength)
            var real = trialStart.addingTimeInterval(Double.random(in: 0...Self.day, using: &g))
            let floor = TimeFloor.memory(g.bool() ? real.addingTimeInterval(-Double.random(in: 0...Self.day, using: &g)) : nil)
            for _ in 0..<g.int(1...15) {
                real = real.addingTimeInterval(Double.random(in: 0...(Self.day / 2), using: &g))
                let trusted: Date? = g.bool() ? real : nil
                let access = Access.decide(trialStartedAt: trialStart, unlocked: false, clock: real, trusted: trusted, floor: floor).access
                let expected: Access = real < end ? .trial(endsAt: end) : .expired
                if access != expected { return "real \(real): \(access), expected \(expected)" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: asking the App Store for a signed time (which can bring up an Apple Account prompt) happens only for a running
    /// trial whose clock looks set back: never for an unlocked buyer, never before a trial, never once the floor ended it.
    @Test func aTrustedTimeIsAskedForOnlyWhenItCouldChangeTheAnswer() {
        let found = counterexample { g in
            let trialStart: Date? = g.int(0...3) == 0 ? nil : Self.start.addingTimeInterval(g.double(-20 * Self.day...20 * Self.day))
            let unlocked = g.int(0...3) == 0
            let clock = g.moment(near: Self.start)
            let floor: Date? = g.bool() ? g.moment(near: Self.start) : nil
            guard Access.needsTrustedTime(trialStart: trialStart, unlocked: unlocked, clock: clock, floor: floor) else { return nil }
            let describe = "start \(String(describing: trialStart)) unlocked \(unlocked) clock \(clock) floor \(String(describing: floor))"
            guard !unlocked, let trialStart else { return describe }
            if let floor, trialStart.addingTimeInterval(Access.trialLength) <= floor { return describe }
            return TimeFloor.clockIsSuspect(clock: clock, floor: floor, trialStart: trialStart) ? nil : describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: a signed App Store time is used only while it is fresh: never before it came, never after `lifetime`, and
    /// within that it moves on with the monotonic clock exactly.
    @Test func aTrustedTimeIsUsedOnlyWhileFresh() {
        let found = counterexample { g in
            let signed = g.moment(near: Self.start)
            let received = g.double(0...1_000_000)
            let uptime = received + g.double(-TrustedTime.lifetime...(2 * TrustedTime.lifetime))
            let value = TrustedTime(signed: signed, receivedAt: received).now(at: uptime)
            let gone = uptime - received
            let fresh = gone >= 0 && gone <= TrustedTime.lifetime
            if fresh != (value != nil) { return "received \(received) uptime \(uptime) -> \(String(describing: value))" }
            if let value, value != signed.addingTimeInterval(gone) { return "moved to \(value), not \(signed.addingTimeInterval(gone))" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (refreshEntitlements serial): App Store reads that answer out of order never put an older answer back over a
    /// newer one (a refund or purchase in between), a read whose caller waits finds its answer applied unless a newer one
    /// already came, and the refund notice appears exactly when an applied answer drops an unlock that was there.
    @Test func entitlementReadsAnsweringOutOfOrderNeverGoBack() async {
        let clock = Self.start
        for index in 0..<150 {
            var g = Gen(seed: 0xB0CC_F11E &+ UInt64(index))
            let script = ScriptedReads()
            let store = Store(clock: { clock }, floor: .memory(), entitlements: { await script.read() }, trustedTime: { nil },
                              uptime: { 0 })
            let count = g.int(1...5)
            var answers: [Store.Entitlements] = []
            var tasks: [Task<Void, Never>] = []
            for read in 0..<count {
                let started: Date? = g.int(0...3) == 0 ? nil : clock.addingTimeInterval(-Double(read + 1) * 3_600)
                answers.append(Store.Entitlements(trialStart: started, unlocked: g.int(0...2) == 0))
                tasks.append(Task { await store.refreshEntitlements() })
                while script.calls <= read { await Task.yield() }
            }
            var applied = -1
            var expected = Access.unknown
            var hadUnlock = false
            var notice = false
            for read in Array(0..<count).shuffled(using: &g) {
                guard let waiting = script.waiting.removeValue(forKey: read) else {
                    Issue.record("case \(index): read \(read) was never waiting")
                    break
                }
                waiting.resume(returning: answers[read])
                await tasks[read].value
                if read > applied {
                    applied = read
                    if hadUnlock, !answers[read].unlocked { notice = true }
                    hadUnlock = answers[read].unlocked
                    expected = Access.resolve(trialStartedAt: answers[read].trialStart, unlocked: answers[read].unlocked, now: clock)
                }
                if store.access != expected || (store.accessNotice != nil) != notice {
                    Issue.record("seed case \(index): answers \(answers), read \(read) done: \(store.access) notice \(store.accessNotice != nil), expected \(expected) notice \(notice)")
                    break
                }
            }
        }
    }

    // MARK: Export gate

    /// Invariant (AGENTS.md 저장은 한 번에 하나): across any sequence of begin/end by the holder, `begin` succeeds exactly when
    /// nobody holds the gate.
    @Test func theExportGateFollowsItsModel() async {
        for index in 0..<300 {
            var g = Gen(seed: 0xB0CC_F11E &+ UInt64(index))
            let gate = ExportGate()
            var held = false
            for step in 0..<g.int(1...30) {
                if held, g.bool() {
                    await gate.end()
                    held = false
                } else {
                    let got = await gate.begin()
                    if got == held { Issue.record("case \(index) step \(step): begin \(got) while held \(held)"); break }
                    if got { held = true }
                }
                if await gate.isBusy != held { Issue.record("case \(index) step \(step): busy disagrees"); break }
            }
        }
    }

    /// Invariant: many exports trying at once (the editor's save and Shortcuts) never hold the gate two at a time, and one of
    /// them gets it.
    @Test func theExportGateIsAMutexUnderContention() async {
        for index in 0..<60 {
            var g = Gen(seed: 0xB0CC_F11E &+ UInt64(index))
            let gate = ExportGate()
            let holders = Holders()
            let tries = g.int(2...24)
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<tries {
                    group.addTask {
                        guard await gate.begin() else { return }
                        await holders.enter()
                        await Task.yield()
                        await holders.leave()
                        await gate.end()
                    }
                }
            }
            let most = await holders.most, total = await holders.total
            if most > 1 || total < 1 { Issue.record("case \(index): \(tries) tries, \(most) at once, \(total) in all"); break }
        }
    }

    // MARK: PRO and allowances

    /// Fixed bug (found here): a frozen identifier (`<look>@<16 hex>`, the engine's form for a take) of a named custom look
    /// was free, though the look itself is PRO; the custom slot's frozen form was already PRO. Invariant: a frozen identifier
    /// is never freer than the look it came from, and `isPro(look)` is `isPro(identifier:)`.
    @Test func aFrozenIdentifierIsNeverFreerThanItsLook() throws {
        let file = try #require(Bundle(for: PropertyToken.self).url(forResource: "base-looks", withExtension: "json"))
        struct Looks: Decodable { struct Look: Decodable { let id: String }; let looks: [Look] }
        let bundled = try JSONDecoder().decode(Looks.self, from: Data(contentsOf: file)).looks.map(\.id)
        let found = counterexample(cases: 1_000) { g in
            let base: String = switch g.int(0...6) {
            case 0: UserLooks.customPrefix + UUID().uuidString
            case 1: CameraLUTRecipe.customIdentifier
            case 2: plainLook.id
            case 3: g.pick(Array(ProLooks.alsoFree))
            case 4: g.text(maxLength: 12)
            default: g.pick(bundled)
            }
            var recipe = CameraLUTRecipe()
            recipe.contrast = g.double(-0.4...0.4)
            let frozen = CameraLUTRecipe.frozenIdentifier(base: base, recipe: recipe)
            if ProLooks.isPro(identifier: base), !ProLooks.isPro(identifier: frozen) { return "\(base) is PRO, \(frozen) is free" }
            let look = FilterLook(id: base, name: "x", group: nil, cube: nil)
            if ProLooks.isPro(look) != ProLooks.isPro(identifier: base) { return "\(base): the look and its id disagree" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (대표 2026-11-28): an imported cube is free exactly while its recipe is untouched; any slider moved makes it PRO.
    @Test func anImportedCubeIsProExactlyWhenTuned() {
        let found = counterexample(cases: 500) { g in
            let id = "user-\(UUID().uuidString)"
            defer { CameraLUTRecipe.setUserRecipe(nil, forIdentifier: id) }
            var recipe = CameraLUTRecipe()
            if g.bool() { recipe.baseChroma = g.pick([1, g.double(0...2)]) }
            if g.bool() { recipe.contrast = g.pick([0, g.double(-0.4...0.4)]) }
            if g.bool() { recipe.warmth = g.pick([0, g.double(-0.04...0.04)]) }
            let clean = UserLooks.sanitized(recipe)
            CameraLUTRecipe.setUserRecipe(clean, forIdentifier: id)
            return ProLooks.isPro(identifier: id) == !clean.isIdentity ? nil : "recipe \(clean): PRO \(ProLooks.isPro(identifier: id))"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (docs/community.md, 대표 2026-11-22): PRO always has room; the free version makes none and keeps one from
    /// the Filter Market; having more never opens room again.
    @Test func theAllowanceIsMonotoneAndProAlwaysHasRoom() {
        let found = counterexample { g in
            let count = g.int(0...10_000), more = count + g.int(0...100)
            if !CustomAllowance.hasRoomToMake(made: count, hasPro: true) || !CustomAllowance.hasRoomToGet(downloaded: count, hasPro: true) {
                return "PRO without room at \(count)"
            }
            if CustomAllowance.hasRoomToMake(made: count, hasPro: false) { return "free makes a look at \(count)" }
            if CustomAllowance.hasRoomToGet(downloaded: count, hasPro: false) != (count < 1) { return "free gets at \(count)" }
            if CustomAllowance.hasRoomToGet(downloaded: more, hasPro: false), !CustomAllowance.hasRoomToGet(downloaded: count, hasPro: false) {
                return "room at \(more) but not at \(count)"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (fix 689e455, damaged stored values must not reach the renderer): an imported cube's stored recipe comes
    /// back with its six values inside the sliders' ranges, whatever was stored (NaN, infinities, extremes), and doing it
    /// twice changes nothing.
    @Test func aStoredRecipeComesBackInsideTheSliders() {
        let found = counterexample { g in
            var recipe = CameraLUTRecipe()
            recipe.baseChroma = g.anyDouble(); recipe.contrast = g.anyDouble(); recipe.warmth = g.anyDouble()
            recipe.tint = g.anyDouble(); recipe.shadows = g.anyDouble(); recipe.highlights = g.anyDouble()
            let clean = UserLooks.sanitized(recipe)
            let inside = UserLooks.Tuning.saturation.contains(clean.baseChroma) && UserLooks.Tuning.contrast.contains(clean.contrast)
                && UserLooks.Tuning.warmth.contains(clean.warmth) && UserLooks.Tuning.tint.contains(clean.tint)
                && UserLooks.Tuning.shadows.contains(clean.shadows) && UserLooks.Tuning.highlights.contains(clean.highlights)
            if !inside { return "\(recipe) -> \(clean)" }
            return UserLooks.sanitized(clean) == clean ? nil : "not idempotent: \(clean)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (found here): a typed name cut at 40 characters could end in a space, so the kept name was not trimmed and
    /// taking it again changed it. Invariant: the name is never empty, at most 40 characters, trimmed, and stable.
    @Test func aCustomNameIsTrimmedShortAndStable() {
        let found = counterexample { g in
            let text = g.int(0...3) == 0 ? String(repeating: "a", count: g.int(30...45)) + g.text(maxLength: 6) : g.text(maxLength: 60)
            let name = UserLooks.customName(text)
            if name.isEmpty || name.count > UserLooks.longestCustomName { return "\(text.debugDescription) -> \(name.debugDescription)" }
            if name != name.trimmingCharacters(in: .whitespacesAndNewlines) { return "untrimmed: \(text.debugDescription) -> \(name.debugDescription)" }
            return UserLooks.customName(name) == name ? nil : "unstable: \(text.debugDescription) -> \(name.debugDescription)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Names

    /// Invariant: `tidied` keeps one space between words, none at the ends, and doing it twice changes nothing; a registered
    /// name is judged as it would be kept.
    @Test func tidiedIsIdempotentAndJudgedAsKept() {
        let found = counterexample(cases: 1_000) { g in
            let text = g.text(maxLength: 30)
            let tidy = NameRules.tidied(text)
            if NameRules.tidied(tidy) != tidy { return "not idempotent: \(text.debugDescription)" }
            if tidy.hasPrefix(" ") || tidy.hasSuffix(" ") || tidy.contains("  ") { return "spaces left: \(tidy.debugDescription)" }
            if NameRules.registrationProblem(text) != NameRules.registrationProblem(tidy) { return "judged differently: \(text.debugDescription)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (docs/community.md): a registered name that passes is non-empty, at most 20 characters and holds no control,
    /// invisible, direction, private-use or emoji scalar, and no character with more than two marks.
    @Test func aPassingRegisteredNameHoldsNothingThatBreaksAField() {
        let found = counterexample(cases: 1_000) { g in
            let text = g.text(maxLength: 24)
            guard NameRules.registrationProblem(text) == nil else { return nil }
            let name = NameRules.tidied(text)
            if name.isEmpty || name.count > NameRules.registrationLength.upperBound { return "length: \(text.debugDescription)" }
            if let bad = name.unicodeScalars.first(where: NameRules.isForbidden) { return "\(text.debugDescription) holds U+\(String(bad.value, radix: 16))" }
            if name.contains(where: { $0.unicodeScalars.filter(NameRules.isMark).count > 2 }) { return "marks: \(text.debugDescription)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: a nickname that passes is 3 to 16 ASCII letters, digits, _ and ., starts with a letter, has no doubled or
    /// final symbol; and the verdict is the same whatever the case (the server keys nicknames lower case).
    @Test func aNicknameVerdictIsStructuralAndCaseBlind() {
        let alphabet = Array("abcdeimnorstxyzADMINOT0123456789_.")
        let found = counterexample(cases: 1_000) { g in
            var text = String((0..<g.int(0...20)).map { _ in g.pick(alphabet) })
            if g.int(0...3) == 0 { text = g.pick(["", "x", "_"]) + g.pick(NameRules.Words.shared.reservedAnywhere + ["root", "staff"]) + text }
            let problem = NameRules.nicknameProblem(text)
            let swapped = String(text.map { $0.isUppercase ? Character($0.lowercased()) : Character($0.uppercased()) })
            if NameRules.nicknameProblem(swapped) != problem { return "\(text) \(String(describing: problem)) but \(swapped) \(String(describing: NameRules.nicknameProblem(swapped)))" }
            guard problem == nil else { return nil }
            let scalars = text.unicodeScalars
            let symbols: Set<Character> = ["_", "."]
            let ok = NameRules.nicknameLength.contains(scalars.count)
                && scalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == ".") }
                && text.first!.isLetter && !symbols.contains(text.last!)
                && !zip(text, text.dropFirst()).contains { symbols.contains($0) && symbols.contains($1) }
                && !NameRules.isReserved(text)
            return ok ? nil : "passed: \(text)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: folding gives runs of a to z only and does not care about case.
    @Test func foldGivesLowerCaseRunsWhateverTheCase() {
        let found = counterexample(cases: 1_000) { g in
            let text = g.text(maxLength: 20)
            let tokens = NameRules.fold(text)
            if tokens.contains(where: { $0.isEmpty || !$0.unicodeScalars.allSatisfy { ("a"..."z").contains($0) } }) { return "\(text.debugDescription) -> \(tokens)" }
            if NameRules.fold(text.uppercased()) != tokens || NameRules.fold(text.lowercased()) != tokens {
                return "\(text.debugDescription): \(tokens), upper \(NameRules.fold(text.uppercased())), lower \(NameRules.fold(text.lowercased()))"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (found here): a letter of the fold list carrying an accent (ǿ, ı̇, ł̣: one character, not a key of the list) fell
    /// out of the name when folding, so "rǿot" did not read as "root" and a bad word spelled so passed. Invariant: a reserved
    /// word or a bad word written in any case, with full-width letters, accents, look-alike letters or digits still reads as
    /// that word.
    @Test func lookalikesOfReservedAndBadWordsAreCaught() {
        let words = NameRules.Words.shared
        let found = counterexample(cases: 600) { g in
            let reserved = g.bool()
            let word: String
            if reserved {
                word = g.pick(words.reservedAnywhere + Array(words.reservedWhole))
            } else {
                word = g.pick(Array(words.whole) + Array(words.anywhere.prefix(200)))
                guard !NameRules.isClean(word) else { return nil }
            }
            let disguised = g.pick(["", " ", "_", "."]) + g.lookalike(of: word, rules: words) + g.pick(["", " ", "_", "."])
            if reserved, !NameRules.isReserved(disguised) { return "\(word) written \(disguised.debugDescription) is not reserved" }
            if !reserved, NameRules.isClean(disguised) { return "\(word) written \(disguised.debugDescription) is clean" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Cities

    /// Invariant: a flag and its two-letter country go both ways for every pair of letters, and anything else is no flag.
    @Test func flagsAndCountriesGoBothWays() {
        let letters = (65...90).map { Character(Unicode.Scalar($0)!) }
        for a in letters {
            for b in letters {
                let code = String([a, b])
                let flag = CityNames.flag(for: code)
                #expect(CityNames.country(ofFlag: flag) == code && CityNames.flag(for: code.lowercased()) == flag, "\(code)")
            }
        }
        let found = counterexample { g in
            let text = g.text(maxLength: 4)
            let flag = CityNames.flag(for: text)
            if !flag.isEmpty, CityNames.country(ofFlag: flag) != text.uppercased() { return "\(text.debugDescription) -> \(flag.debugDescription)" }
            if let country = CityNames.country(ofFlag: text), !(country.count == 2 && country.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }) {
                return "flag \(text.debugDescription) -> \(country)"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (docs/community.md): a custom look is offered only cities of its country whose name it has not used, in any case.
    @Test func cityChoicesNeverOfferATakenName() {
        let names = ["Seoul", "Busan", "Daegu", "Tokyo", "Osaka", "Paris", "Nice", "Lyon", "Rome", "Milan"]
        let found = counterexample { g in
            let cities = (0..<g.int(0...12)).map { City(id: $0, name: g.pick(names), country: g.pick(["KR", "JP", "FR", "IT"]), population: g.int(0...1_000_000)) }
            let taken = Set((0..<g.int(0...5)).map { _ in g.bool() ? g.pick(names).uppercased() : g.pick(names).lowercased() })
            let country = g.pick(["KR", "jp", "Fr", "IT", "US"])
            let choices = CityNames.choices(country: country, taken: taken, in: cities)
            let takenLower = Set(taken.map { $0.lowercased() })
            if let bad = choices.first(where: { $0.country != country.uppercased() || takenLower.contains($0.name.lowercased()) }) {
                return "\(bad) offered for \(country) with \(taken)"
            }
            let missed = cities.filter { $0.country == country.uppercased() && !takenLower.contains($0.name.lowercased()) }
            return missed == choices ? nil : "left out \(missed.count - choices.count)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fixed bug (found here): a row whose country was two characters but not two letters ("ßa", "é1") was kept, and
    /// "ßa".uppercased() is three letters, so it had no flag. Invariant: every kept city has a name of 1 to 40 characters and
    /// a country of two letters A to Z.
    @Test func aParsedCityHasANameAndATwoLetterCountry() throws {
        let found = try counterexample(cases: 1_000) { g in
            let rows: [[Any]] = (0..<g.int(0...6)).map { _ in
                var row: [Any] = [g.int(-5...1_000_000), g.text(maxLength: 44), g.text(maxLength: 3), g.int(0...10_000_000)]
                if g.int(0...5) == 0 { row[2] = g.pick(["KR", "kr", "ßa", "é1", "🇰🇷", "K"]) }
                if g.int(0...7) == 0 { row.removeLast() }
                if g.int(0...7) == 0 { row[0] = "12" }
                return row
            }
            let data = try JSONSerialization.data(withJSONObject: ["cities": rows])
            for city in CityNames.parse(data) {
                let ok = (1...40).contains(city.name.count) && city.country.count == 2
                    && city.country.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }
                if !ok { return "kept \(city.name.debugDescription) / \(city.country.debugDescription)" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Filter Market client

    /// Fixed bug (3e5f281, requests signed on a wrong phone clock were refused): a request is signed with the device clock
    /// moved by the server's offset, and an offset that is not a number never changes it.
    @Test func signingTimeIsTheDeviceClockMovedByTheServer() {
        let found = counterexample { g in
            let device = Date(timeIntervalSince1970: g.double(0...4_000_000_000))
            let offset = g.int(0...4) == 0 ? g.pick([Double.nan, .infinity, -.infinity]) : g.double(-1e9...1e9)
            let time = MarketClient.signingTime(device: device, offset: offset)
            let expected = Int((device.timeIntervalSince1970 + (offset.isFinite ? offset : 0)).rounded())
            return time == expected ? nil : "device \(device) offset \(offset) -> \(time)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant (3e5f281): an HTTP Date header reads back to the second it names, and a garbage header is either refused or
    /// gives a time that signing can carry (an `Int` that does not trap).
    @Test func aDateHeaderReadsBackAndGarbageCannotTrapSigning() {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let now = Date()
        let found = counterexample(cases: 1_000) { g in
            let date = Date(timeIntervalSince1970: Double(g.int(0...250_000_000_000)))
            let header = format.string(from: date)
            if MarketClient.serverTime(g.pick(["", " "]) + header + g.pick(["", " "])) != date { return "\(header) does not read back" }
            let garbage: String = switch g.int(0...3) {
            case 0: g.text(maxLength: 30)
            case 1: "Sun, 29 Nov \(g.int(0...Int.max)) 05:12:00 GMT"
            case 2: "Sun, \(g.int(-99...99)) Nov 2026 \(g.int(-99...99)):\(g.int(-99...99)):00 GMT"
            default: header.replacingOccurrences(of: "GMT", with: g.pick(["UTC", "PST", "+0900", "XYZ", ""]))
            }
            guard let server = MarketClient.serverTime(garbage) else { return nil }
            let sum = now.timeIntervalSince1970 + server.timeIntervalSince(now)
            return sum.isFinite && abs(sum) < 9e18 ? nil : "\(garbage.debugDescription) -> \(server) would trap"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: a profile photo address the server names opens only on the market's own host, under /v1/creators/<hex>/avatar.
    @Test func anAvatarAddressNeverLeavesTheMarket() throws {
        let base = try #require(URL(string: "https://market.example.test"))
        let pieces = ["/", "v1", "creators", "ab12", "avatar", "..", "%2e%2e", "%2F", "?v=1", "?x=1", "#f", "//evil.test", "https:", "@evil.test",
                      "\\", "ABCDEF", "zz", ":", "?v=a/b", " ", "\u{0}", "?v=", "&v=2"]
        let found = counterexample { g in
            var path = g.pick(["/v1/creators/", "", "//", "https://evil.test/v1/creators/"])
            for _ in 0..<g.int(0...7) { path += g.pick(pieces) }
            if g.int(0...3) == 0 { path = "/v1/creators/\(g.pick(["ab12", "0", "FFFF"]))/avatar" + g.pick(["", "?v=3", "?v=x_y-1"]) }
            guard let url = MarketClient.avatarURL(path: path, base: base) else { return nil }
            let segments = url.path.split(separator: "/", omittingEmptySubsequences: false)
            let ok = url.scheme == "https" && url.host == base.host && url.port == nil && url.user == nil
                && segments.count == 5 && segments[1] == "v1" && segments[2] == "creators" && segments[4] == "avatar"
                && !segments[3].isEmpty && segments[3].allSatisfy(\.isHexDigit)
            return ok ? nil : "\(path.debugDescription) -> \(url.absoluteString)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Invariant: the photo memory never holds more than its budget, counts its bytes right, and keeps the photo just stored
    /// (when it fits).
    @Test func thePhotoMemoryStaysInsideItsBudget() {
        let found = counterexample(cases: 1_000) { g in
            var memo = PhotoMemo(budget: g.int(0...5_000))
            var model: [String: Int] = [:]
            for step in 0..<g.int(1...40) {
                let path = "p\(g.int(0...8))"
                if g.int(0...3) == 0 {
                    if let data = memo.value(for: path), data.count != model[path] { return "step \(step): wrong bytes for \(path)" }
                    continue
                }
                let size = g.int(0...2_000)
                memo.store(Data(count: size), for: path)
                if size <= memo.budget { model[path] = size }
                if memo.bytes > memo.budget { return "step \(step): \(memo.bytes) over \(memo.budget)" }
                if size <= memo.budget, memo.value(for: path)?.count != size { return "step \(step): \(path) of \(size) not kept" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }
}

// MARK: Helpers

private final class PropertyToken {}

/// App Store reads that answer only when the test says so, numbered in the order they began.
@MainActor private final class ScriptedReads {
    var calls = 0
    var waiting: [Int: CheckedContinuation<Store.Entitlements, Never>] = [:]

    func read() async -> Store.Entitlements {
        let index = calls
        calls += 1
        return await withCheckedContinuation { waiting[index] = $0 }
    }
}

private actor Holders {
    private var now = 0
    private(set) var most = 0
    private(set) var total = 0

    func enter() { now += 1; total += 1; most = max(most, now) }
    func leave() { now -= 1 }
}

private extension Gen {
    /// A moment for a clock reading: mostly near `base` (minutes to years either way), sometimes exactly the tolerance
    /// away, the distant past or future, or an infinity.
    mutating func moment(near base: Date) -> Date {
        switch int(0...15) {
        case 0: return .distantPast
        case 1: return .distantFuture
        case 2: return Date(timeIntervalSinceReferenceDate: .infinity)
        case 3: return Date(timeIntervalSinceReferenceDate: -.infinity)
        case 4: return base.addingTimeInterval(pick([-1, 1]) * TimeFloor.tolerance)
        case 5: return base
        case 6, 7: return base.addingTimeInterval(Double.random(in: -3_600...3_600, using: &self))
        default: return base.addingTimeInterval(Double.random(in: -(5 * 365 * 86_400)...(5 * 365 * 86_400), using: &self))
        }
    }

    /// A clock someone set: back a little or a lot, forward, to the trial's start or end, or something absurd.
    mutating func setClock(real: Date, trialStart: Date) -> Date {
        let end = trialStart.addingTimeInterval(Access.trialLength)
        switch int(0...9) {
        case 0: return real.addingTimeInterval(-Double.random(in: 0...(30 * 86_400), using: &self))
        case 1: return real.addingTimeInterval(-Double.random(in: 0...TimeFloor.tolerance, using: &self))
        case 2: return real.addingTimeInterval(Double.random(in: 0...(400 * 86_400), using: &self))
        case 3: return trialStart
        case 4: return end.addingTimeInterval(-1)
        case 5: return pick([Date.distantPast, Date.distantFuture])
        case 6: return Date(timeIntervalSinceReferenceDate: pick([Double.infinity, -.infinity]))
        case 7: return trialStart.addingTimeInterval(-Double.random(in: 0...(365 * 86_400), using: &self))
        default: return Date(timeIntervalSince1970: Double.random(in: 0...4_000_000_000, using: &self))
        }
    }

    /// `word` written to look like itself: each letter in either case, full width, with accents, or as a digit, symbol or
    /// letter of the rules' fold and leet lists that stands for it.
    mutating func lookalike(of word: String, rules: NameRules.Words) -> String {
        let marks = ["\u{301}", "\u{300}", "\u{308}", "\u{323}", "\u{30A}"]
        var out = ""
        for letter in word {
            let s = String(letter)
            let stand = rules.leet.filter { $0.value == s }.map(\.key) + rules.fold.filter { $0.value == s }.map(\.key)
            var piece: String
            switch int(0...5) {
            case 0 where !stand.isEmpty: piece = pick(stand)
            case 1 where ("a"..."z").contains(s): piece = String(Unicode.Scalar(0xFF41 + (letter.unicodeScalars.first!.value - 97))!)
            case 2: piece = s.uppercased()
            default: piece = s
            }
            if bool() { piece = bool() ? piece.uppercased() : piece }
            if int(0...2) == 0 { piece += pick(marks) }
            out += piece
        }
        return out
    }
}
