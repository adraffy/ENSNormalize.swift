//
//  Fixtures.swift
//  ENSNormalizeTests
//

import Foundation

@testable import ENSNormalize

enum Fixtures {

    struct Test: Decodable {
        var name: String
        var norm: String?
        var error: Bool?
        var comment: String?
    }

    struct Message: Decodable {
        var name: String
        var error: String
    }

    static func url(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).json"])
        }
        return url
    }

    /// Reads JSON that may contain lone surrogates, eg. "a\ud900z", which Foundation rejects:
    /// they are replaced with the placeholder text `{{D900}}` and restored by `codepoints(_:)`.
    static func read<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
        let s = try String(contentsOf: url(name), encoding: .utf8)
        let lone = try NSRegularExpression(
            pattern:
                #"\\u(d[89ab][0-9a-f]{2})(?!\\ud[c-f])|(?<!\\ud[89ab][0-9a-f]{2})\\u(d[c-f][0-9a-f]{2})"#,
            options: .caseInsensitive
        )
        let safe = lone.stringByReplacingMatches(
            in: s,
            range: NSRange(s.startIndex..., in: s),
            withTemplate: "{{$1$2}}"
        )
        return try JSONDecoder().decode(T.self, from: Data(safe.utf8))
    }

    /// String => [Cp], restoring lone surrogates
    static func codepoints(_ s: String) -> [Cp] {
        guard s.contains("{{") else { return explode(s) }
        var cps: [Cp] = []
        var rest = Substring(s)
        while let open = rest.range(of: "{{"), let close = rest[open.upperBound...].range(of: "}}"),
            let cp = Cp(rest[open.upperBound..<close.lowerBound], radix: 16)
        {
            cps += explode(String(rest[..<open.lowerBound]))
            cps.append(cp)
            rest = rest[close.upperBound...]
        }
        return cps + explode(String(rest))
    }

    static let tests: [Test] = try! read("tests", as: [Test].self).filter { $0.name != "version" }
    static let messages: [Message] = try! read("messages", as: [Message].self)

}
