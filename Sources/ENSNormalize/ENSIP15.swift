//
//  ENSIP15.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/23/25.
//

import Foundation

/// [ENSIP-15](https://docs.ens.domains/ensip/15) name normalization.
///
/// Mirrors the reference implementation step for step, including the error messages:
/// [ens-normalize-derive/src/ensip15.ts](https://github.com/adraffy/ens-normalize-derive/blob/main/src/ensip15.ts)
public final class ENSIP15: Sendable {

    public static let shared = ENSIP15(NF())

    public static func normalize(_ name: String) throws(NormError) -> String {
        return try implode(try shared.normalize(explode(name)))
    }

    public static func beautify(_ name: String) throws(NormError) -> String {
        return try implode(try shared.beautify(explode(name)))
    }

    public static func normalizeFragment(
        _ frag: String,
        decompose: Bool = false
    ) throws(NormError) -> String {
        return try implode(
            try shared.normalizeFragment(explode(frag), decompose: decompose)
        )
    }

    public convenience init(_ nf: NF) {
        guard
            let url = Bundle.module.url(
                forResource: "spec",
                withExtension: "bin"
            )
        else {
            fatalError("Missing: spec.bin")
        }
        self.init(nf, Decoder(try! Data(contentsOf: url)))
    }

    public let nf: NF
    public let shouldEscape: Set<Cp>
    public let ignored: Set<Cp>
    public let combiningMarks: Set<Cp>
    public let maxNonSpacingMarks: UInt8
    public let nonSpacingMarks: Set<Cp>
    public let nfcCheck: Set<Cp>
    public let fenced: [Cp: String]
    public let mapped: [Cp: [Cp]]
    /// in priority order: the first group that contains every character names the label
    public let groups: [Group]
    public let emojis: [EmojiSequence]
    public let wholes: [Whole]

    /// confusable or unique character => whole
    public let confusables: [Cp: Whole]
    let emojiRoot: EmojiNode
    let possiblyValid: Set<Cp>

    public let ASCII: Group
    public let EMOJI: Group

    package init(_ nf: NF, _ decoder: Decoder) {
        self.nf = nf
        shouldEscape = decoder.readSet()
        ignored = decoder.readSet()
        combiningMarks = decoder.readSet()
        maxNonSpacingMarks = UInt8(decoder.readUnsigned())
        nonSpacingMarks = decoder.readSet()
        nfcCheck = decoder.readSet()
        fenced = decoder.readNamed()
        mapped = decoder.readMapped()
        groups = decoder.readGroups()
        emojis = decoder.readTree { EmojiSequence(cast($0)) }
        wholes = decoder.readWholes(groups)

        // precompute: emoji trie (FE0F is optional everywhere it appears)
        let emojiRoot = EmojiNodeBuilder()
        for emoji in emojis {
            var nodes = [emojiRoot]
            for cp in emoji.beautified {
                if cp == FE0F {
                    nodes.append(contentsOf: nodes.map { $0.then(cp) })
                } else {
                    nodes = nodes.map { $0.then(cp) }
                }
            }
            for x in nodes {
                x.emoji = emoji
            }
        }
        self.emojiRoot = emojiRoot.build()

        // precompute: possibly valid
        var valid: Set<Cp> = []
        var multi: Set<Cp> = []
        for g in groups {
            for v in [g.primary, g.secondary] {
                for cp in v where !valid.insert(cp).inserted {
                    multi.insert(cp)
                }
            }
        }
        possiblyValid = valid.union(nf.D(Array(valid))).union([STOP])

        // precompute: confusables
        // members of a whole that aren't valid in any whole are confusable
        var confusables: [Cp: Whole] = [:]
        var wholeValid: Set<Cp> = []
        for case .confusable(let valid, _, _) in wholes {
            wholeValid.formUnion(valid)
        }
        for x in wholes {
            if case .confusable(_, let confused, _) = x {
                for cp in confused where !wholeValid.contains(cp) {
                    confusables[cp] = x
                }
            }
        }
        // characters in exactly one group that aren't confusable are unique
        for cp in valid.subtracting(multi) where confusables[cp] == nil {
            confusables[cp] = .unique
        }
        self.confusables = confusables

        // precompute: special groups
        ASCII = Group(-1, .ascii, "ASCII", possiblyValid.filter(isASCII))
        EMOJI = Group(-1, .emoji, "Emoji", [])
    }

    // MARK: - API

    public func normalize(_ cps: [Cp]) throws(NormError) -> [Cp] {
        return join(try split(cps).map { (cps) throws(NormError) in
            try applyNorm(cps)
        })
    }

    public func beautify(_ cps: [Cp]) throws(NormError) -> [Cp] {
        return join(try split(cps).map { (cps) throws(NormError) in
            try applyNorm(cps, beautify: true)
        })
    }

    /// Normalize without validation: map, ignore, NFC (or NFD), and remove FE0F from emoji.
    public func normalizeFragment(
        _ cps: [Cp],
        decompose: Bool = false
    ) throws(NormError) -> [Cp] {
        return flattenTokens(try outputTokenize(cps, decompose))
    }

    @available(*, deprecated, renamed: "normalizeFragment(_:decompose:)")
    public func normalizeFragment(
        _ cps: [Cp],
        decomposed: Bool
    ) throws(NormError) -> [Cp] {
        return try normalizeFragment(cps, decompose: decomposed)
    }

    /// The label's type: `ASCII`, `EMOJI`, or one of `groups`.
    public func group(ofLabel label: String) throws(NormError) -> Group {
        let tokens = try outputTokenize(explode(label), false)
        return try checkValidLabel(flattenTokens(tokens), tokens)
    }

    func flattenTokens(_ tokens: [OutputToken], beautify: Bool = false) -> [Cp] {
        return tokens.flatMap {
            switch $0 {
            case .emoji(let emoji):
                return beautify ? emoji.beautified : emoji.normalized
            case .text(let cps):
                return cps
            }
        }
    }

    func applyNorm(_ cps: [Cp], beautify: Bool = false) throws(NormError) -> [Cp] {
        let tokens = try outputTokenize(cps, false)
        let norm = flattenTokens(tokens, beautify: beautify)
        let group = try checkValidLabel(norm, tokens)
        if beautify && group.name != "Greek" {
            // ξ => Ξ if not greek
            return norm.map { $0 == 0x3BE ? 0x39E : $0 }
        }
        return norm
    }

    // MARK: - Safe Strings

    /// printable: `"X"‎ {HEX}`, otherwise: `{HEX}`
    public func safeCodepoint(_ cp: Cp) -> String {
        var s = ""
        if !shouldEscape.contains(cp) && Unicode.Scalar(cp) != nil {
            // U+200E after the closing quote resets the bidi direction
            // https://www.w3.org/International/questions/qa-bidi-unicode-controls#exceptions
            s.append("\"\(safeImplode([cp]))\"\u{200E} ")
        }
        s.append(toHexEscape(cp))
        return s
    }

    /// Printable form: a leading combining mark gets a dotted circle,
    /// escaped characters become `{HEX}`, and if longer than `max`,
    /// the middle is replaced with an ellipsis.
    public func safeImplode<C: Collection>(_ cps: C, max: Int = .max) -> String
    where C.Element == Cp {
        var v = Array(cps)
        if v.count > max {
            let half = max >> 1
            v = v.prefix(half) + [ELLIPSIS] + v.suffix(half)
        }
        var s = ""
        if let first = v.first, combiningMarks.contains(first) {
            s.unicodeScalars.append(Unicode.Scalar(DOTTED_CIRCLE)!)
        }
        for cp in v {
            if !shouldEscape.contains(cp), let scalar = Unicode.Scalar(cp) {
                s.unicodeScalars.append(scalar)
            } else {
                s.append(toHexEscape(cp))
            }
        }
        return s
    }

    // MARK: - Tokenize

    public func outputTokenize(_ cps: [Cp], _ decompose: Bool) throws(NormError)
        -> [OutputToken]
    {
        var ret: [OutputToken] = []
        var buf: [Cp] = []
        let n = cps.count
        var i = 0
        while i < n {
            if let (emoji, after) = findEmoji(cps, i) {
                if !buf.isEmpty {
                    ret.append(.text(decompose ? nf.D(buf) : nf.C(buf)))
                    buf.removeAll()
                }
                ret.append(.emoji(emoji))
                i = after
            } else {
                let cp = cps[i]
                if possiblyValid.contains(cp) {
                    buf.append(cp)
                } else if let replace = mapped[cp] {
                    buf += replace
                } else if !ignored.contains(cp) {
                    throw NormError.disallowedCharacter(safeCodepoint(cp), cp)
                }
                i += 1
            }
        }
        if !buf.isEmpty {
            ret.append(.text(decompose ? nf.D(buf) : nf.C(buf)))
        }
        return ret
    }

    /// longest emoji match starting at `start`
    func findEmoji(_ cps: [Cp], _ start: Int) -> (EmojiSequence, Int)? {
        var found: (EmojiSequence, Int)?
        var node = emojiRoot
        var i = start
        while i < cps.count, let next = node.children?[cps[i]] {
            node = next
            i += 1
            if let e = node.emoji {
                found = (e, i)
            }
        }
        return found
    }

    // MARK: - Validation

    func checkValidLabel(_ norm: [Cp], _ tokens: [OutputToken]) throws(NormError)
        -> Group
    {
        if norm.isEmpty {
            throw NormError.emptyLabel
        }
        try checkLeadingUnderscore(norm)
        let emoji = tokens.count > 1 || tokens[0].isEmoji
        if !emoji && norm.allSatisfy(isASCII) {
            try checkLabelExtension(norm)
            return ASCII
        }
        let chars = tokens.flatMap {
            if case .text(let cps) = $0 {
                return cps
            }
            return []
        }
        if chars.isEmpty {
            return EMOJI
        }
        try checkCombiningMarks(tokens)
        try checkFenced(norm)
        // unique, in order of appearance
        var seen: Set<Cp> = []
        let unique = chars.filter { seen.insert($0).inserted }
        let group = try determineGroup(unique, chars)
        try checkGroup(group, chars)  // need text in order
        try checkWhole(group, unique)  // only need unique text
        return group
    }

    func checkLeadingUnderscore(_ cps: [Cp]) throws(NormError) {
        guard let last = cps.lastIndex(of: UNDERSCORE) else { return }
        if cps[..<last].contains(where: { $0 != UNDERSCORE }) {
            throw NormError.invalidUnderscore
        }
    }

    func checkLabelExtension(_ ascii: [Cp]) throws(NormError) {
        if ascii.count >= 4 && ascii[2] == HYPHEN && ascii[3] == HYPHEN {
            throw NormError.invalidLabelExtension(safeImplode(ascii.prefix(4)))
        }
    }

    func checkCombiningMarks(_ tokens: [OutputToken]) throws(NormError) {
        for (i, t) in tokens.enumerated() {
            if case .text(let cps) = t, combiningMarks.contains(cps[0]) {
                if i == 0 {
                    throw NormError.cmLeading(safeCodepoint(cps[0]))
                } else if case .emoji(let prev) = tokens[i - 1] {
                    throw NormError.cmAfterEmoji(prev, safeImplode([cps[0]]))
                }
            }
        }
    }

    func checkFenced(_ cps: [Cp]) throws(NormError) {
        if let name = fenced[cps[0]] {
            throw NormError.fencedLeading(name)
        }
        let n = cps.count
        var last = -1
        var prev = ""
        for i in 1..<n {
            if let name = fenced[cps[i]] {
                if last == i {
                    throw NormError.fencedAdjacent(left: prev, right: name)
                }
                last = i + 1
                prev = name
            }
        }
        if last == n {
            throw NormError.fencedTrailing(prev)
        }
    }

    /// The first group (in priority order) that contains every character.
    /// - unique: the distinct characters of the label, in order of appearance
    /// - chars: the label's text (without emoji)
    func determineGroup(_ unique: [Cp], _ chars: [Cp]) throws(NormError) -> Group {
        var gs = groups
        var n = gs.count
        for cp in unique {
            var m = 0
            for i in 0..<n where gs[i].contains(cp) {
                gs[m] = gs[i]
                m += 1
            }
            if m == 0 {
                if !groups.contains(where: { $0.contains(cp) }) {
                    // the character was composed of valid parts
                    // but it's NFC form is invalid
                    throw NormError.disallowedCharacter(safeCodepoint(cp), cp)
                } else {
                    // there is no group that contains all these characters
                    // throw using the highest priority group that matched
                    // https://www.unicode.org/reports/tr39/#mixed_script_confusables
                    throw groupMemberError(gs[0], cp, chars)
                }
            }
            n = m
            if n == 1 { break }  // there is only one group left
        }
        return gs[0]
    }

    func checkGroup(_ group: Group, _ cps: [Cp]) throws(NormError) {
        for cp in cps where !group.contains(cp) {
            throw groupMemberError(group, cp, cps)
        }
        if group.cmWhitelisted { return }
        // a combining mark inherits the script of its base (UAX-24), so in a group
        // without a combining mark whitelist, the base must be one of the group's
        // own (primary) characters, not a shared extra, eg. Arabic "-" + U+064B.
        // a leading combining mark (or one after an emoji) was already rejected,
        // so the base is in the same text
        var base = cps[0]
        for cp in cps.dropFirst() {
            if !combiningMarks.contains(cp) {
                base = cp
            } else if !group.primary.contains(base) {
                throw NormError.cmBase(
                    "\(safeImplode([base])) + \(safeImplode([cp]))",
                    group
                )
            }
        }
        // https://www.unicode.org/reports/tr39/#Optional_Detection
        let decomposed = nf.D(cps)
        let e = decomposed.count
        var i = 1
        while i < e {
            if nonSpacingMarks.contains(decomposed[i]) {
                var j = i + 1
                while j < e {
                    let cp = decomposed[j]
                    if !nonSpacingMarks.contains(cp) { break }
                    // a. Forbid sequences of the same nonspacing mark.
                    if decomposed[i..<j].contains(cp) {
                        throw NormError.nsmDuplicate(safeCodepoint(cp), cp)
                    }
                    j += 1
                }
                // b. Forbid sequences of more than 4 nonspacing marks (gc=Mn or gc=Me).
                let n = j - i
                if n > maxNonSpacingMarks {
                    let v = Array(decomposed[(i - 1)..<j])
                    throw NormError.nsmExcessive(
                        "\"\(safeImplode(v))\"\u{200E} (\(n)/\(maxNonSpacingMarks))",
                        v
                    )
                }
                i = j
            }
            i += 1
        }
    }

    func checkWhole(_ group: Group, _ unique: [Cp]) throws(NormError) {
        var maker: [Int]?
        var shared: [Cp] = []
        for cp in unique {
            switch confusables[cp] {
            case .unique:
                return  // unique, non-confusable
            case .confusable(_, _, let complements):
                let complement = complements[cp]!  // exists by construction
                let next = maker?.filter(complement.contains) ?? complement
                if next.isEmpty { return }  // no group can make a lookalike
                maker = next
            case .none:
                shared.append(cp)
            }
        }
        for i in maker ?? [] {
            let other = groups[i]
            if shared.allSatisfy(other.contains) {
                throw NormError.confusable(group, other: other)
            }
        }
    }

    /// The character isn't a member of the group.
    /// - chars: the label's text, to find the base of a combining mark
    func groupMemberError(_ group: Group, _ cp: Cp, _ chars: [Cp]) -> NormError {
        if combiningMarks.contains(cp), var i = chars.firstIndex(of: cp) {
            // the mark exists in some group, but not with this text:
            // name its base, not an unrelated group (eg. "x" + U+0302 isn't Restricted[Cher])
            // its first occurrence is where the check failed.
            // skip earlier marks on the same base. chars[0] isn't a combining mark
            repeat { i -= 1 } while i > 0 && combiningMarks.contains(chars[i])
            return .cmUnsupported("\(safeImplode([chars[i]])) + \(safeImplode([cp]))")
        }
        return .illegalMixture(
            safeCodepoint(cp),
            cp,
            group,
            other: groups.first { $0.primary.contains(cp) }
        )
    }

}
