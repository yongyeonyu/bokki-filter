import Foundation

/// What a nickname or a registered look's name may be (docs/community.md). The words come from `name-rules.json`, which the
/// server reads too (server/src/names.js); both fold a name the same way before they look, so they agree. The app's check is a
/// courtesy, the server's is the one that counts.
enum NameRules {
    enum Problem: String, Sendable, CaseIterable {
        case empty, tooShort, tooLong, characters, start, symbols, reserved, notAllowed

        var message: String {
            switch self {
            case .empty: "Type a name."
            case .tooShort: "Use at least \(NameRules.nicknameLength.lowerBound) characters."
            case .tooLong: "That name is too long."
            case .characters: "Use English letters, numbers, _ and . only."
            case .start: "Start with a letter."
            case .symbols: "_ and . can't be doubled or end the name."
            case .reserved: "That name is reserved."
            case .notAllowed: "That name isn't allowed."
            }
        }
    }

    static let nicknameLength = 3...16
    static let registrationLength = 1...20

    // MARK: Nickname: 3 to 16 English letters, digits, _ and ., starting with a letter

    static func nicknameProblem(_ text: String) -> Problem? {
        let scalars = text.unicodeScalars
        guard !text.isEmpty else { return .empty }
        guard scalars.allSatisfy({ $0.isASCII && (isLetter($0) || isDigit($0) || $0 == "_" || $0 == ".") }) else { return .characters }
        if scalars.count < nicknameLength.lowerBound { return .tooShort }
        if scalars.count > nicknameLength.upperBound { return .tooLong }
        guard let first = scalars.first, isLetter(first) else { return .start }
        let symbols: Set<Character> = ["_", "."]
        if let last = text.last, symbols.contains(last) { return .symbols }
        for (a, b) in zip(text, text.dropFirst()) where symbols.contains(a) && symbols.contains(b) { return .symbols }
        if isReserved(text) { return .reserved }
        if !isClean(text) { return .notAllowed }
        return nil
    }

    /// The nickname as the server keys it: one per spelling, whatever the case.
    static func nicknameKey(_ text: String) -> String { text.lowercased() }

    // MARK: A registered look's name: any language, but nothing that breaks out of a text field

    /// The name trimmed and with runs of spaces made one, as it would be kept.
    static func tidied(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " }).joined(separator: " ")
    }

    static func registrationProblem(_ text: String) -> Problem? {
        let name = tidied(text)
        guard !name.isEmpty else { return .empty }
        if name.count > registrationLength.upperBound { return .tooLong }
        for scalar in name.unicodeScalars where isForbidden(scalar) { return .characters }
        for character in name where character.unicodeScalars.filter(isMark).count > 2 { return .characters }
        if !isClean(name) { return .notAllowed }
        return nil
    }

    /// Controls, invisible format characters (zero width, direction overrides), private use, unassigned, line breaks other
    /// than a plain space, and emoji.
    static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        switch properties.generalCategory {
        case .control, .format, .privateUse, .unassigned, .surrogate, .lineSeparator, .paragraphSeparator: return true
        case .spaceSeparator: return scalar != " "
        default: break
        }
        if properties.isEmojiPresentation { return true }
        if properties.isEmoji, !scalar.isASCII, properties.generalCategory == .otherSymbol { return true }
        // Variation selectors and the emoji tag characters.
        return (0xFE00...0xFE0F).contains(scalar.value) || (0xE0000...0xE007F).contains(scalar.value)
    }

    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .enclosingMark: true
        default: false
        }
    }

    // MARK: Words

    /// True when the name holds none of the words, however it is spelled (sh1t, f_u_c_k, fuuuck).
    static func isClean(_ text: String) -> Bool {
        let rules = Words.shared
        let tokens = fold(text, rules: rules)
        var joined = tokens.joined()
        var squeezed = squeeze(joined)
        for allowed in rules.allow {
            joined = joined.replacingOccurrences(of: allowed, with: "-")
            squeezed = squeezed.replacingOccurrences(of: squeeze(allowed), with: "-")
        }
        for word in rules.anywhere where joined.contains(word) { return false }
        for token in tokens where hasStretched(token, rules: rules) { return false }
        for word in rules.anywhereSqueezed where squeezed.contains(word) { return false }
        for token in tokens where rules.whole.contains(token) || rules.wholeSqueezed.contains(squeeze(token)) { return false }
        for token in tokens {
            let tokenRuns = runs(token)
            if rules.wholeRuns.contains(where: { containsStretched(tokenRuns, $0, whole: true) }) { return false }
        }
        return true
    }

    /// The stretched spelling is looked for inside one token, never across a space: letters that meet at a word boundary
    /// ("Bamboo Observatory", "Beef Fennel") are not a stretched letter. A match inside an allowed word, itself stretched or not
    /// ("shiiitake", "therapisst"), is forgiven: the token squeezed, with the squeezed allowed words taken out, must still hold
    /// the squeezed word.
    static func hasStretched(_ token: String, rules: Words = .shared) -> Bool {
        let tokenRuns = runs(token)
        var squeezed = squeeze(token)
        for allowed in rules.allow { squeezed = squeezed.replacingOccurrences(of: squeeze(allowed), with: "-") }
        for (word, wordRuns) in zip(rules.anywhere, rules.anywhereRuns)
        where containsStretched(tokenRuns, wordRuns) && squeezed.contains(squeeze(word)) { return true }
        return false
    }

    static func isReserved(_ text: String) -> Bool {
        let rules = Words.shared
        let tokens = fold(text, rules: rules)
        let joined = tokens.joined()
        if rules.reservedAnywhere.contains(where: { joined.contains($0) }) { return true }
        return tokens.contains { rules.reservedWhole.contains($0) }
    }

    /// Lower case, accents off, digits and symbols read as the letters they stand for, then cut into runs of a to z.
    static func fold(_ text: String, rules: Words = .shared) -> [String] {
        var mapped = ""
        for character in text.lowercased() {
            let s = String(character)
            mapped += rules.fold[s] ?? s
        }
        let decomposed = mapped.decomposedStringWithCompatibilityMapping.unicodeScalars.filter { !isMark($0) }
        var tokens: [String] = []
        var current = ""
        // The fold list again, scalar by scalar: an accent on one of its letters (ǿ, ł̣) made a character that is not a key, and
        // only now is the accent off.
        for scalar in decomposed.flatMap({ (rules.fold[String($0)] ?? String($0)).unicodeScalars }) {
            let s = String(scalar)
            let letter = rules.leet[s] ?? s
            if letter.count == 1, let c = letter.unicodeScalars.first, c.isASCII, isLetter(c) {
                current += letter
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// The text cut into runs of one letter: "jerrrk" is j1 e1 r3 k1.
    static func runs(_ text: String) -> [(Character, Int)] {
        var out: [(Character, Int)] = []
        for character in text {
            if let last = out.last, last.0 == character { out[out.count - 1].1 += 1 } else { out.append((character, 1)) }
        }
        return out
    }

    /// A letter said more times than the word has it still spells the word ("jerrrkoff"); one said fewer times does not ("cons"
    /// is not "coons"): the word's runs line up with the text's, each text run at least as long.
    static func containsStretched(_ text: [(Character, Int)], _ word: [(Character, Int)], whole: Bool = false) -> Bool {
        guard !word.isEmpty, word.count <= text.count else { return false }
        if whole && word.count != text.count { return false }
        for start in 0...(text.count - word.count) {
            if word.indices.allSatisfy({ text[start + $0].0 == word[$0].0 && text[start + $0].1 >= word[$0].1 }) { return true }
            if whole { break }
        }
        return false
    }

    /// Every run of one letter made a single letter.
    static func squeeze(_ text: String) -> String {
        var out = ""
        for character in text where character != out.last { out.append(character) }
        return out
    }

    private static func isLetter(_ s: Unicode.Scalar) -> Bool { ("a"..."z").contains(s) || ("A"..."Z").contains(s) }
    private static func isDigit(_ s: Unicode.Scalar) -> Bool { ("0"..."9").contains(s) }

    /// The words, read once from the bundled `name-rules.json`. A missing or broken file means no words, not a crash; the
    /// server checks again.
    struct Words: Sendable {
        var leet: [String: String] = [:]
        var fold: [String: String] = [:]
        var anywhere: [String] = []
        var anywhereSqueezed: [String] = []
        var whole: Set<String> = []
        var wholeSqueezed: Set<String> = []
        /// The words cut into runs of one letter, for `containsStretched`.
        var anywhereRuns: [[(Character, Int)]] = []
        var wholeRuns: [[(Character, Int)]] = []
        var allow: [String] = []
        var reservedAnywhere: [String] = []
        var reservedWhole: Set<String> = []

        static let shared = Words(bundle: .main)

        init(bundle: Bundle) {
            let data = bundle.url(forResource: "name-rules", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
            self.init(data: data ?? Data())
        }

        init(data: Data) {
            struct File: Decodable {
                let version: Int
                let leet: [String: String], fold: [String: String]
                let anywhere: [String], whole: [String], allow: [String]
                let reservedAnywhere: [String], reservedWhole: [String]
            }
            guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == 1 else { return }
            leet = file.leet
            fold = file.fold
            anywhere = file.anywhere
            // Squeezing a word with a double letter makes a shorter one ("coons" -> "cons") that sits in ordinary words.
            anywhereSqueezed = file.anywhere.filter { NameRules.squeeze($0) == $0 }
            whole = Set(file.whole)
            wholeSqueezed = Set(file.whole.filter { NameRules.squeeze($0) == $0 })
            anywhereRuns = file.anywhere.map(NameRules.runs)
            wholeRuns = file.whole.map(NameRules.runs)
            allow = file.allow.sorted { $0.count > $1.count }
            reservedAnywhere = file.reservedAnywhere
            reservedWhole = Set(file.reservedWhole)
        }
    }
}
