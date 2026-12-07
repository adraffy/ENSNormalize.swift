//
//  Encoder.swift
//  compress
//
//  The inverse of ENSNormalize/Decoder.swift.
//

/// Writes data as a stream of unsigned symbols.
struct Encoder {

    private(set) var symbols: [Int] = []

    mutating func symbol(_ i: Int) {
        precondition(i >= 0, "expected unsigned: \(i)")
        symbols.append(i)
    }

    /// length + deltas
    mutating func string(_ s: String) {
        let v = s.unicodeScalars.map { Int($0.value) }
        symbol(v.count)
        unsortedDeltas(v)
    }

    /// a set: singletons and runs
    mutating func unique<S: Sequence>(_ cps: S) where S.Element: BinaryInteger {
        let v = Set(cps.map { Int($0) }).sorted()
        var v1: [Int] = []  // singletons
        var vX: [Int] = []  // run starts
        var vS: [Int] = []  // run lengths
        var i = 0
        while i < v.count {
            var j = i + 1
            while j < v.count && v[j] == v[j - 1] + 1 { j += 1 }
            if j - i == 1 {
                v1.append(v[i])
            } else {
                vX.append(v[i])
                vS.append(j - i)
            }
            i = j
        }
        symbol(v1.count)
        sortedAscending(v1)
        symbol(vX.count)
        sortedAscending(vX)
        unsortedDeltas(vS)
    }

    /// strictly increasing
    mutating func sortedAscending(_ v: [Int]) {
        var prev = -1
        for x in v {
            symbol(x - prev - 1)
            prev = x
        }
    }

    /// signed deltas, zigzag encoded
    mutating func unsortedDeltas(_ v: [Int]) {
        var prev = -1
        for x in v {
            let d = x - prev
            symbol(d < 0 ? ~(d << 1) : (d << 1))
            prev = x
        }
    }

    /// a trie of sequences: leaves, then branches (recursive)
    mutating func tree(_ m: [[Int]], depth: Int = 0) {
        var leaves: Set<Int> = []
        var buckets: [Int: [[Int]]] = [:]
        for v in m {
            let key = v[depth]
            if depth == v.count - 1 {
                leaves.insert(key)
            } else {
                buckets[key, default: []].append(v)
            }
        }
        symbol(leaves.count)
        sortedAscending(leaves.sorted())
        let keys = buckets.keys.sorted()
        symbol(keys.count)
        sortedAscending(keys)
        for key in keys {
            tree(buckets[key]!, depth: depth + 1)
        }
    }

}

/// Bits are written least-significant first within each byte.
struct BitWriter {

    private(set) var bytes: [UInt8] = []
    private var value: UInt8 = 0
    private var width = 0

    var bitCount: Int {
        return bytes.count * 8 + width
    }

    mutating func bit(_ x: Bool) {
        if x { value |= 1 << width }
        width += 1
        if width == 8 {
            bytes.append(value)
            value = 0
            width = 0
        }
    }

    mutating func repeated(_ n: Int, _ x: Bool) {
        for _ in 0..<n { bit(x) }
    }

    mutating func unary(_ n: Int) {
        repeated(n, true)
        bit(false)
    }

    /// most-significant first
    mutating func binary(_ x: Int, _ w: Int) {
        var b = 1 << (w - 1)
        while b > 0 {
            bit(x & b != 0)
            b >>= 1
        }
    }

    mutating func finish() -> [UInt8] {
        while width > 0 { bit(false) }
        return bytes
    }

}
