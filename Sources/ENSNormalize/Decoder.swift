//
//  Decoder.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/26/25.
//

import Foundation

private func asSigned(_ i: Int) -> Int {
    return (i & 1) != 0 ? (~i >> 1) : (i >> 1)
}

/// Reads the compressed payloads (`spec.bin`, `nf.bin`) written by `swift run compress`.
///
/// Format: a header of bucket widths (unary deltas, terminated by 0), then a stream of
/// unsigned symbols. A symbol in bucket `i` is `i` one-bits, a zero-bit (except in the
/// last bucket), and `width[i]` bits of offset into that bucket.
package final class Decoder {

    let bytes: [UInt8]
    var index = 0
    var word: UInt8 = 0
    var mask: UInt8 = 0
    private(set) var magic: [Int] = []

    package init(_ data: Data) {
        self.bytes = [UInt8](data)
        var w = 0
        while true {
            let dw = readUnary()
            if dw == 0 { break }
            w += dw
            magic.append(w)
        }
        precondition(!magic.isEmpty, "invalid payload: no widths")
    }

    func readBit() -> Bool {
        if mask == 0 {
            precondition(index < bytes.count, "invalid payload: truncated")
            word = bytes[index]
            index += 1
            mask = 1
        }
        let bit = (word & mask) != 0
        mask <<= 1
        return bit
    }

    func readUnary() -> Int {
        var x = 0
        while readBit() { x += 1 }
        return x
    }

    func readBinary(_ w: Int) -> Int {
        var x = 0
        var b = 1 << (w - 1)
        while b > 0 {
            if readBit() { x |= b }
            b >>= 1
        }
        return x
    }

    package func readUnsigned() -> Int {
        var a = 0
        var i = 0
        while true {
            let w = magic[i]
            i += 1
            if i == magic.count || !readBit() { return a + readBinary(w) }
            a += 1 << w
        }
    }

    func readArray(_ count: Int, fn: (Int, Int) -> Int) -> [Int] {
        var v: [Int] = []
        v.reserveCapacity(count)
        var prev: Int = -1
        for _ in 0..<count {
            prev = fn(prev, readUnsigned())
            v.append(prev)
        }
        return v
    }

    func readSortedAscending(_ count: Int) -> [Int] {
        return readArray(count) { $0 + 1 + $1 }
    }

    func readUnsortedDeltas(_ count: Int) -> [Int] {
        return readArray(count) { $0 + asSigned($1) }
    }

    /// sorted, distinct
    func readUnique() -> [Int] {
        var v = readSortedAscending(readUnsigned())
        let n = readUnsigned()
        if n > 0 {
            let vX = readSortedAscending(n)
            let vS = readUnsortedDeltas(n)
            v.reserveCapacity(v.count + vS.reduce(0, +))
            for (x, s) in zip(vX, vS) {
                v.append(contentsOf: x..<(x + s))
            }
            v.sort()
        }
        return v
    }

    func readTree<T>(_ fn: ([Int]) -> T) -> [T] {
        var v: [T] = []
        var path: [Int] = []
        readTree(&v, fn, &path)
        return v
    }

    private func readTree<T>(
        _ results: inout [T],
        _ fn: ([Int]) -> T,
        _ path: inout [Int]
    ) {
        let depth = path.count
        path.append(0)
        for x in readSortedAscending(readUnsigned()) {
            path[depth] = x
            results.append(fn(path))
        }
        for x in readSortedAscending(readUnsigned()) {
            path[depth] = x
            readTree(&results, fn, &path)
        }
        path.removeLast()
    }

    // MARK: - Cp

    func readString() -> String {
        return try! implode(cast(readUnsortedDeltas(readUnsigned())))
    }

    func readSet() -> Set<Cp> {
        return Set(cast(readUnique()))
    }

    func readNamed() -> [Cp: String] {
        var ret: [Cp: String] = [:]
        for cp in readSortedAscending(readUnsigned()) {
            ret[Cp(cp)] = readString()
        }
        return ret
    }

    func readMapped() -> [Cp: [Cp]] {
        var ret: [Cp: [Cp]] = [:]
        while true {
            let w = readUnsigned()
            if w == 0 { break }
            let keys = readUnique()
            let n = keys.count
            var m = Array(repeating: [Cp](repeating: 0, count: w), count: n)
            for j in 0..<w {
                for (i, x) in readUnsortedDeltas(n).enumerated() {
                    m[i][j] = Cp(x)
                }
            }
            for (key, cps) in zip(keys, m) {
                ret[Cp(key)] = cps
            }
        }
        return ret
    }

    func readGroups() -> [Group] {
        var ret: [Group] = []
        while true {
            let name = readString()
            if name.isEmpty { break }
            let bits = readUnsigned()
            let kind: Group.Kind = (bits & 1) != 0 ? .restricted : .unrestricted
            let cm = (bits & 2) != 0
            ret.append(Group(ret.count, kind, name, readSet(), readSet(), cm))
        }
        return ret
    }

    /// Reads the whole-script confusables and connects each member to the groups
    /// (outside of its own extent) that contain a lookalike.
    func readWholes(_ groups: [Group]) -> [Whole] {
        struct Extent {
            var groups: [Int] = []  // ordered
            var set: Set<Int> = []
            var cps: [Cp] = []
        }
        var ret: [Whole] = []
        while true {
            let confused = cast(readUnique())
            if confused.isEmpty { break }
            let valid = cast(readUnique())
            // iterate in a deterministic order (sorted by cp) so the extents,
            // and therefore the error messages, match the reference
            var extents: [Extent] = []
            for cp in (valid + confused).sorted() {
                let gs = groups.indices.filter { groups[$0].contains(cp) }
                let k: Int
                if let i = extents.firstIndex(where: { e in
                    gs.contains(where: e.set.contains)
                }) {
                    k = i
                } else {
                    k = extents.count
                    extents.append(Extent())
                }
                extents[k].cps.append(cp)
                for g in gs where extents[k].set.insert(g).inserted {
                    extents[k].groups.append(g)
                }
            }
            let union = extents.flatMap(\.groups)
            var complements: [Cp: [Int]] = [:]
            for extent in extents {
                var seen: Set<Int> = []
                let complement = union.filter {
                    !extent.set.contains($0) && seen.insert($0).inserted
                }
                for cp in extent.cps {
                    complements[cp] = complement
                }
            }
            ret.append(
                .confusable(
                    valid: Set(valid),
                    confused: Set(confused),
                    complements: complements
                )
            )
        }
        return ret
    }

}
