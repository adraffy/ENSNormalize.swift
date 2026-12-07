//
//  Cp.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/24/25.
//

public typealias Cp = UInt32

let STOP: Cp = 0x2E  // .
let HYPHEN: Cp = 0x2D  // -
let UNDERSCORE: Cp = 0x5F  // _
let ZWJ: Cp = 0x200D
let FE0F: Cp = 0xFE0F
let DOTTED_CIRCLE: Cp = 0x25CC  // ◌
let LRM: Cp = 0x200E  // left-to-right mark
let ELLIPSIS: Cp = 0x2026  // …

func cast<T: BinaryInteger>(_ v: [T]) -> [Cp] {
    return v.map { Cp($0) }
}

func implode(_ cps: some Sequence<Cp>) throws(NormError) -> String {
    // this fails for surrogates and above MAX_CP (0x10FFFF)
    var s = String.UnicodeScalarView()
    for cp in cps {
        guard let scalar = Unicode.Scalar(cp) else {
            throw NormError.unrepresentable(cp)
        }
        s.append(scalar)
    }
    return String(s)
}

func explode(_ s: String) -> [Cp] {
    return s.unicodeScalars.map { $0.value }
}

func join(_ cps: [[Cp]]) -> [Cp] {
    return Array(cps.joined(separator: [STOP]))
}

func split(_ cps: [Cp]) -> [[Cp]] {
    if cps.isEmpty { return [] }
    return cps.split(separator: STOP, omittingEmptySubsequences: false).map(
        Array.init
    )
}

func isASCII(_ cp: Cp) -> Bool {
    return cp < 0x80
}

func toHex(_ cp: Cp) -> String {
    let s = String(cp, radix: 16, uppercase: true)
    return s.count < 2 ? "0" + s : s
}

func toHexEscape(_ cp: Cp) -> String {
    return "{\(toHex(cp))}"
}

func toHexSequence(_ cps: some Sequence<Cp>) -> String {
    return cps.map(toHex).joined(separator: " ")
}
