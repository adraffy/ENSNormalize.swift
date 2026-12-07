//
//  Magic.swift
//  compress
//

/// A prefix code for unsigned integers: an increasing list of bucket widths.
///
/// Bucket `i` holds `2^width[i]` values. A symbol in bucket `i` is written as `i` one-bits,
/// a zero-bit (except in the last bucket), then `width[i]` bits of offset into the bucket.
struct Magic {

    let widths: [Int]

    init(_ widths: [Int]) {
        precondition(!widths.isEmpty && widths[0] > 0, "invalid widths")
        precondition(zip(widths, widths.dropFirst()).allSatisfy(<), "widths not increasing")
        self.widths = widths
    }

    /// largest symbol that can be encoded
    var capacity: Int {
        return widths.reduce(0) { $0 + (1 << $1) }
    }

    func encode(_ symbols: [Int]) -> [UInt8] {
        var w = BitWriter()
        var prev = 0
        for x in widths {
            w.unary(x - prev)
            prev = x
        }
        w.unary(0)
        let last = widths.count - 1
        for var x in symbols {
            for (i, width) in widths.enumerated() {
                let n = 1 << width
                if x < n {
                    w.repeated(i, true)
                    if i < last { w.bit(false) }
                    w.binary(x, width)
                    break
                }
                precondition(i < last, "symbol too large: \(x)")
                x -= n
            }
        }
        return w.finish()
    }

    /// The widths that produce the fewest bits (exact, via branch and bound).
    static func optimal(for symbols: [Int], maxWidth: Int = 21) -> Magic {
        // histogram of distinct values
        var counts: [Int: Int] = [:]
        for x in symbols { counts[x, default: 0] += 1 }
        let values = counts.keys.sorted()
        var cumulative = [0]  // cumulative[i] = count of values[..<i]
        for x in values { cumulative.append(cumulative.last! + counts[x]!) }
        let total = cumulative.last!
        let maxValue = values.last ?? 0
        // number of symbols < x
        func below(_ x: Int) -> Int {
            var lo = 0
            var hi = values.count
            while lo < hi {
                let mid = (lo + hi) >> 1
                if values[mid] < x { lo = mid + 1 } else { hi = mid }
            }
            return cumulative[lo]
        }
        var best = Int.max
        var bestWidths: [Int] = []
        var path: [Int] = []
        // bits: cost so far, offset: start of the next bucket, done: symbols already covered
        func search(bits: Int, offset: Int, done: Int) {
            let i = path.count
            let prev = path.last ?? 0
            for w in (prev + 1)...maxWidth {
                // header: unary(w - prev) + terminator
                let header = bits + (w - prev + 1)
                let end = offset + (1 << w)
                if end > maxValue {
                    // last bucket: no zero-bit, and the header ends with unary(0)
                    let cost = header + 1 + (total - done) * (i + w)
                    if cost < best {
                        best = cost
                        bestWidths = path + [w]
                    }
                    break  // wider is never better as the last bucket
                }
                let covered = below(end)
                let cost = header + (covered - done) * (i + 1 + w)
                // lower bound: every remaining symbol needs at least i + 1 + w bits
                if cost + (total - covered) * (i + 1 + w) >= best { continue }
                path.append(w)
                search(bits: cost, offset: end, done: covered)
                path.removeLast()
            }
        }
        search(bits: 0, offset: 0, done: 0)
        precondition(!bestWidths.isEmpty, "no widths cover \(maxValue)")
        return Magic(bestWidths)
    }

}
