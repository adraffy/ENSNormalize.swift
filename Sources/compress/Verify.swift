//
//  Verify.swift
//  compress
//
//  Decode the payloads with the library and compare against the JSON.
//

import Foundation
import ENSNormalize

struct VerifyError: Error, CustomStringConvertible {
    let description: String
}

private func check(_ ok: Bool, _ what: @autoclosure () -> String) throws {
    if !ok { throw VerifyError(description: "mismatch: \(what())") }
}

func verify(spec: SpecJSON, nf nfJSON: NFJSON, specBytes: [UInt8], nfBytes: [UInt8]) throws {
    let nf = NF(ENSNormalize.Decoder(Data(nfBytes)))
    try check(nf.unicodeVersion == nfJSON.unicodeVersion, "unicode version")
    try check(nf.exclusions == Set(nfJSON.exclusions), "exclusions")
    try check(nf.quickCheck == Set(nfJSON.qc), "qc")
    try check(nf.decomps.count == nfJSON.decomp.count, "decomp count")
    for x in nfJSON.decomp {
        // 2-character decompositions are stored reversed
        try check(nf.decomps[x.cp] == x.cps.reversed(), "decomp \(x.cp)")
    }
    let ranks = Dictionary(grouping: nf.ranks.keys) { nf.ranks[$0]! }
        .sorted { $0.key < $1.key }.map { Set($0.value) }
    try check(ranks == nfJSON.ranks.map(Set.init), "ranks")

    let ens = ENSIP15(nf, ENSNormalize.Decoder(Data(specBytes)))
    try check(ens.shouldEscape == Set(spec.escape), "escape")
    try check(ens.ignored == Set(spec.ignored), "ignored")
    try check(ens.combiningMarks == Set(spec.cm), "cm")
    try check(Int(ens.maxNonSpacingMarks) == spec.nsm_max, "nsm_max")
    try check(ens.nonSpacingMarks == Set(spec.nsm), "nsm")
    try check(ens.nfcCheck == Set(spec.nfc_check), "nfc_check")
    try check(
        ens.fenced == Dictionary(uniqueKeysWithValues: spec.fenced.map { ($0.cp, $0.name) }),
        "fenced"
    )
    try check(
        ens.mapped == Dictionary(uniqueKeysWithValues: spec.mapped.map { ($0.cp, $0.cps) }),
        "mapped"
    )
    try check(ens.groups.count == spec.groups.count, "group count")
    for (g, x) in zip(ens.groups, spec.groups) {
        try check(g.name == x.name, "group name \(x.name)")
        try check(g.isRestricted == (x.restricted == true), "restricted \(x.name)")
        try check(g.cmWhitelisted == (x.cm != nil), "cm \(x.name)")
        try check(g.primary == Set(x.primary), "primary \(x.name)")
        try check(g.secondary == Set(x.secondary ?? []), "secondary \(x.name)")
    }
    try check(
        Set(ens.emojis.map(\.beautified)) == Set(spec.emoji) && ens.emojis.count == spec.emoji.count,
        "emoji"
    )
    try check(ens.wholes.count == spec.wholes.count, "whole count")
    for (w, x) in zip(ens.wholes, spec.wholes) {
        guard case .confusable(let valid, let confused, _) = w else {
            throw VerifyError(description: "mismatch: whole")
        }
        try check(valid == Set(x.valid) && confused == Set(x.confused), "whole")
    }
}
