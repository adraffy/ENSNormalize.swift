//
//  NormError.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/24/25.
//

import Foundation

/// Errors are safe to print: the `String` payloads are already escaped.
///
/// The messages match the reference implementation,
/// [ens-normalize-derive](https://github.com/adraffy/ens-normalize-derive/blob/main/src/ensip15.ts).
public enum NormError: Error, Equatable, LocalizedError, CustomStringConvertible {

    case unrepresentable(Cp)
    case emptyLabel
    /// quoted codepoint
    case disallowedCharacter(String, Cp)
    case invalidUnderscore
    /// the first 4 characters
    case invalidLabelExtension(String)
    /// quoted codepoint
    case cmLeading(String)
    /// emoji, combining mark
    case cmAfterEmoji(EmojiSequence, String)
    /// `base + mark`, group: in a group without a combining mark whitelist,
    /// the base of a combining mark must be primary in that group
    case cmBase(String, Group)
    /// `base + mark`: the combining mark doesn't belong to the group of the label
    case cmUnsupported(String)
    case fencedLeading(String)
    case fencedAdjacent(left: String, right: String)
    case fencedTrailing(String)
    /// quoted codepoint, codepoint, group, group where the codepoint is primary
    case illegalMixture(String, Cp, Group, other: Group?)
    /// quoted sequence with count, decomposed sequence
    case nsmExcessive(String, [Cp])
    /// quoted codepoint, codepoint
    case nsmDuplicate(String, Cp)
    case confusable(Group, other: Group)

    public var message: String {
        switch self {
        case .unrepresentable(let cp):
            return "unrepresentable Unicode scalar: \(toHexEscape(cp))"
        case .emptyLabel:
            return "empty label"
        case .disallowedCharacter(let what, _):
            return "disallowed character: \(what)"
        case .invalidUnderscore:
            return "underscore allowed only at start"
        case .invalidLabelExtension(let what):
            return "invalid label extension: \"\(what)\""
        case .cmLeading:
            return "illegal placement: leading combining mark"
        case .cmAfterEmoji(let emoji, let what):
            return
                "illegal placement: emoji + combining mark: \"\(emoji.normalizedForm) + \(what)\""
        case .cmBase(let what, let group):
            return "illegal placement: combining mark on non-\(group): \"\(what)\""
        case .cmUnsupported(let what):
            return "illegal placement: unsupported combining mark: \"\(what)\""
        case .fencedLeading(let what):
            return "illegal placement: leading \(what)"
        case .fencedAdjacent(let left, let right):
            return "illegal placement: \(left) + \(right)"
        case .fencedTrailing(let what):
            return "illegal placement: trailing \(what)"
        case .illegalMixture(let what, _, let group, let other):
            if let other {
                return "illegal mixture: \(group) + \(other) \(what)"
            }
            return "illegal mixture: \(group) + \(what)"
        case .nsmDuplicate(let what, _):
            return "duplicate non-spacing marks: \(what)"
        case .nsmExcessive(let what, _):
            return "excessive non-spacing marks: \(what)"
        case .confusable(let group, let other):
            return "whole-script confusable: \(group)/\(other)"
        }
    }

    public var errorDescription: String? {
        return message
    }

    public var description: String {
        return message
    }

}
