//
//  StringExt.swift
//  ENSNormalize
//
//  Created by raffy.eth on 8/23/25.
//

extension String {

    /// ENSIP-15 normalize: throws `NormError` on invalid names.
    public func ensNormalized() throws(NormError) -> String {
        return try ENSIP15.normalize(self)
    }

    /// Like `ensNormalized()` but emoji keep FE0F and non-Greek "ξ" becomes "Ξ".
    public func ensBeautified() throws(NormError) -> String {
        return try ENSIP15.beautify(self)
    }

}
