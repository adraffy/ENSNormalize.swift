//
//  EmojiSequence.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/24/25.
//

public struct EmojiSequence: Sendable, Hashable, CustomStringConvertible {

    /// without FE0F
    public let normalized: [Cp]
    /// fully-qualified
    public let beautified: [Cp]

    init(_ cps: [Cp]) {
        beautified = cps
        normalized = cps.contains(FE0F) ? cps.filter { $0 != FE0F } : cps
    }

    public var normalizedForm: String {
        return try! implode(normalized)
    }

    public var beautifiedForm: String {
        return try! implode(beautified)
    }

    @available(*, deprecated, renamed: "beautifiedForm")
    public var beautifedForm: String {
        return beautifiedForm
    }

    public var isMangled: Bool {
        return normalized.count < beautified.count
    }

    public var hasZWJ: Bool {
        return normalized.contains(ZWJ)
    }

    public var description: String {
        return beautifiedForm
    }

}
