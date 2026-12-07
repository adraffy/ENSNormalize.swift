//
//  Group.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/24/25.
//

public struct Group: Sendable, Hashable, CustomStringConvertible {

    public enum Kind: Sendable {
        case ascii
        case emoji
        case unrestricted
        case restricted
    }

    /// eg. "Latin" or "Bopo" (see `description` for the label type)
    public let name: String
    public let kind: Kind
    /// index into `ENSIP15.groups` (priority order) or -1
    public let index: Int
    /// true if combining marks are limited to precomposed characters
    public let cmWhitelisted: Bool
    public let primary: Set<Cp>
    public let secondary: Set<Cp>

    init(
        _ index: Int,
        _ kind: Kind,
        _ name: String,
        _ primary: Set<Cp>,
        _ secondary: Set<Cp> = [],
        _ cm: Bool = false
    ) {
        self.index = index
        self.kind = kind
        self.name = name
        self.cmWhitelisted = cm
        self.primary = primary
        self.secondary = secondary
    }

    public func contains(_ cp: Cp) -> Bool {
        return primary.contains(cp) || secondary.contains(cp)
    }

    public var isRestricted: Bool {
        return kind == .restricted
    }

    /// the label type, eg. "Latin" or "Restricted[Bopo]"
    public var description: String {
        return isRestricted ? "Restricted[\(name)]" : name
    }

    // groups are identified by their index and name: comparing (or hashing)
    // the character sets is unnecessary and expensive
    public static func == (a: Group, b: Group) -> Bool {
        return a.index == b.index && a.kind == b.kind && a.name == b.name
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(index)
        hasher.combine(name)
    }

}
