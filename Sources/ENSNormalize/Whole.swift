//
//  Whole.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/26/25.
//

/// A whole-script confusable set.
public enum Whole: Sendable {

    /// - valid: members that are allowed to be confusable
    /// - confused: members that are confusable
    /// - complements: member => indices into `ENSIP15.groups` (in priority order)
    ///   of the groups outside of its own extent that contain a lookalike
    case confusable(
        valid: Set<Cp>,
        confused: Set<Cp>,
        complements: [Cp: [Int]]
    )
    /// A character that belongs to exactly one group and isn't confusable.
    case unique

}
