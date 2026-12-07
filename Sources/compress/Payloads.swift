//
//  Payloads.swift
//  compress
//
//  ens-normalize-derive output (spec.json, nf.json) => symbols
//

import ENSNormalize

struct SpecJSON: Decodable {

    struct Group: Decodable {
        let name: String
        let restricted: Bool?
        let primary: [Cp]
        let secondary: [Cp]?
        /// present (possibly empty) if combining marks are whitelisted
        let cm: [Cp]?
    }

    struct Whole: Decodable {
        let valid: [Cp]
        let confused: [Cp]
    }

    /// [cp, [cp...]]
    struct Mapped: Decodable {
        let cp: Cp
        let cps: [Cp]
        init(from decoder: any Swift.Decoder) throws {
            var c = try decoder.unkeyedContainer()
            cp = try c.decode(Cp.self)
            cps = try c.decode([Cp].self)
        }
    }

    /// [cp, name]
    struct Fenced: Decodable {
        let cp: Cp
        let name: String
        init(from decoder: any Swift.Decoder) throws {
            var c = try decoder.unkeyedContainer()
            cp = try c.decode(Cp.self)
            name = try c.decode(String.self)
        }
    }

    let created: String
    let unicode: String
    let cldr: String
    let emoji: [[Cp]]
    let ignored: [Cp]
    let mapped: [Mapped]
    let fenced: [Fenced]
    let wholes: [Whole]
    let cm: [Cp]
    let nsm: [Cp]
    let nsm_max: Int
    let escape: [Cp]
    let groups: [Group]
    let nfc_check: [Cp]

}

struct NFJSON: Decodable {

    /// [cp, [cp] or [cp, cp]]
    struct Decomp: Decodable {
        let cp: Cp
        let cps: [Cp]
        init(from decoder: any Swift.Decoder) throws {
            var c = try decoder.unkeyedContainer()
            cp = try c.decode(Cp.self)
            cps = try c.decode([Cp].self)
        }
    }

    let created: String
    let unicode: String
    let ranks: [[Cp]]
    let exclusions: [Cp]
    let decomp: [Decomp]
    let qc: [Cp]

    /// "18.0.0 (2026-...)" => "18.0.0"
    var unicodeVersion: String {
        return String(unicode.split(separator: " ")[0])
    }

}

func flags(_ g: SpecJSON.Group) -> Int {
    return (g.restricted == true ? 1 : 0) | (g.cm != nil ? 2 : 0)
}

// the order must match ENSIP15.init(_:_:)
func encodeSpec(_ spec: SpecJSON) -> [Int] {
    var enc = Encoder()
    enc.unique(spec.escape)
    enc.unique(spec.ignored)
    enc.unique(spec.cm)
    enc.symbol(spec.nsm_max)
    enc.unique(spec.nsm)
    enc.unique(spec.nfc_check)

    let fenced = spec.fenced.sorted { $0.cp < $1.cp }
    enc.symbol(fenced.count)
    enc.sortedAscending(fenced.map { Int($0.cp) })
    for x in fenced { enc.string(x.name) }

    // mapped: bucket by length, keys as a set, then each column of values
    let buckets = Dictionary(grouping: spec.mapped, by: \.cps.count)
    for w in buckets.keys.sorted() {
        let v = buckets[w]!.sorted { $0.cp < $1.cp }
        enc.symbol(w)
        enc.unique(v.map(\.cp))
        for j in 0..<w {
            enc.unsortedDeltas(v.map { Int($0.cps[j]) })
        }
    }
    enc.symbol(0)

    for g in spec.groups {
        precondition(!g.name.isEmpty, "group without a name")
        enc.string(g.name)
        enc.symbol(flags(g))
        enc.unique(g.primary)
        enc.unique(g.secondary ?? [])
    }
    enc.string("")

    enc.tree(spec.emoji.map { $0.map(Int.init) })

    for w in spec.wholes {
        precondition(!w.confused.isEmpty, "whole without confused")
        enc.unique(w.confused)
        enc.unique(w.valid)
    }
    enc.unique([Int]())

    return enc.symbols
}

// the order must match NF.init(_:)
func encodeNF(_ nf: NFJSON) -> [Int] {
    var enc = Encoder()
    enc.string(nf.unicodeVersion)
    enc.unique(nf.exclusions)
    enc.unique(nf.qc)

    let decomp = nf.decomp.sorted { $0.cp < $1.cp }
    let decomp1 = decomp.filter { $0.cps.count == 1 }
    let decomp2 = decomp.filter { $0.cps.count == 2 }
    precondition(decomp1.count + decomp2.count == decomp.count, "decomp length")
    enc.unique(decomp1.map(\.cp))
    enc.unsortedDeltas(decomp1.map { Int($0.cps[0]) })
    enc.unique(decomp2.map(\.cp))
    enc.unsortedDeltas(decomp2.map { Int($0.cps[0]) })
    enc.unsortedDeltas(decomp2.map { Int($0.cps[1]) })

    for v in nf.ranks {
        precondition(!v.isEmpty, "empty rank")
        enc.unique(v)
    }
    enc.unique([Int]())

    return enc.symbols
}
