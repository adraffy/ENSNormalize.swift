//
//  main.swift
//  compress
//
//  Usage:
//    swift run compress                     # derive/*.json => Sources/ENSNormalize/data/*.bin
//    swift run compress --check             # exit 1 if the payloads are stale
//    swift run compress --download [ref]    # fetch ens-normalize-derive output (default: main), then compress
//

import ENSNormalize
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(CryptoKit)
    import CryptoKit
#endif

let REPO = "adraffy/ens-normalize-derive"

let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // compress
    .deletingLastPathComponent()  // Sources
    .deletingLastPathComponent()
let deriveDir = root.appendingPathComponent("derive")
let resourcesDir = root.appendingPathComponent("Sources/ENSNormalize/data")
let testsDir = root.appendingPathComponent("Tests/ENSNormalizeTests/tests")

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data("error: \(msg)\n".utf8))
    exit(1)
}

func sha256(_ data: Data) -> String? {
    #if canImport(CryptoKit)
        guard #available(macOS 10.15, *) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    #else
        return nil
    #endif
}

func fetch(_ url: URL, accept: String? = nil) async throws -> Data {
    // the package declares no platforms (the library supports any macOS), so gate the newer API
    guard #available(macOS 12, *) else { fail("--download requires macOS 12") }
    var req = URLRequest(url: url)
    if let accept { req.setValue(accept, forHTTPHeaderField: "Accept") }
    let (data, res) = try await URLSession.shared.data(for: req)
    guard let res = res as? HTTPURLResponse, res.statusCode == 200 else {
        fail("\(url): \((res as? HTTPURLResponse)?.statusCode ?? 0)")
    }
    return data
}

func download(_ ref: String) async throws {
    // resolve the ref to a commit so the files are consistent
    let sha = String(
        decoding: try await fetch(
            URL(string: "https://api.github.com/repos/\(REPO)/commits/\(ref)")!,
            accept: "application/vnd.github.sha"
        ),
        as: UTF8.self
    ).trimmingCharacters(in: .whitespacesAndNewlines)
    print("\(REPO)@\(ref) => \(sha)")
    let files: [(String, URL)] = [
        ("spec.json", deriveDir),
        ("nf.json", deriveDir),
        ("tests.json", testsDir),
        ("nf-tests.json", testsDir),
    ]
    for (name, dir) in files {
        let url = URL(string: "https://raw.githubusercontent.com/\(REPO)/\(sha)/output/\(name)")!
        let data = try await fetch(url)
        try data.write(to: dir.appendingPathComponent(name))
        print("  \(name): \(data.count) bytes")
    }
    let source = """
        {
        \t"repo": "https://github.com/\(REPO)",
        \t"commit": "\(sha)"
        }

        """
    try Data(source.utf8).write(to: deriveDir.appendingPathComponent("source.json"))
}

var args = Array(CommandLine.arguments.dropFirst())
var checkOnly = false
while let arg = args.first {
    args.removeFirst()
    switch arg {
    case "--check":
        checkOnly = true
    case "--download":
        let ref = args.first.flatMap { $0.hasPrefix("-") ? nil : $0 } ?? "main"
        if args.first == ref { args.removeFirst() }
        try await download(ref)
    default:
        fail("unknown argument: \(arg)")
    }
}

let specData = try Data(contentsOf: deriveDir.appendingPathComponent("spec.json"))
let nfData = try Data(contentsOf: deriveDir.appendingPathComponent("nf.json"))
let spec = try JSONDecoder().decode(SpecJSON.self, from: specData)
let nf = try JSONDecoder().decode(NFJSON.self, from: nfData)
print("Unicode: \(spec.unicode)")
print("   CLDR: \(spec.cldr)")
print("Created: \(spec.created)")

// the tests must be for this spec
if let specHash = sha256(specData), let nfHash = sha256(nfData) {
    print("   Spec: \(specHash)")
    print("     NF: \(nfHash)")
    // the first test is {name: "version", spec_hash, nf_hash, ...}
    let tests = try String(contentsOf: testsDir.appendingPathComponent("tests.json"), encoding: .utf8)
    // tests.json can contain lone surrogates (eg. "\\ud900") which Foundation rejects
    let lone = try NSRegularExpression(
        pattern: #"\\u(d[89ab][0-9a-f]{2})(?!\\ud[c-f])|(?<!\\ud[89ab][0-9a-f]{2})\\u(d[c-f][0-9a-f]{2})"#,
        options: .caseInsensitive
    )
    let safe = lone.stringByReplacingMatches(
        in: tests,
        range: NSRange(tests.startIndex..., in: tests),
        withTemplate: "?"
    )
    let version = (try JSONSerialization.jsonObject(with: Data(safe.utf8)) as? [[String: Any]])?.first
    if version?["name"] as? String == "version" {
        if let h = version?["spec_hash"] as? String, h != specHash { fail("tests.json is for spec \(h)") }
        if let h = version?["nf_hash"] as? String, h != nfHash { fail("tests.json is for nf \(h)") }
    }
}

let outputs: [(name: String, symbols: [Int])] = [
    ("nf.bin", encodeNF(nf)),
    ("spec.bin", encodeSpec(spec)),
]
var bytes: [String: [UInt8]] = [:]
var stale: [String] = []
for (name, symbols) in outputs {
    let magic = Magic.optimal(for: symbols)
    let v = magic.encode(symbols)
    bytes[name] = v
    print("\(name): \(v.count) bytes, \(symbols.count) symbols, widths \(magic.widths)")
    let url = resourcesDir.appendingPathComponent(name)
    if (try? Data(contentsOf: url)) != Data(v) {
        stale.append(name)
    }
}

try verify(spec: spec, nf: nf, specBytes: bytes["spec.bin"]!, nfBytes: bytes["nf.bin"]!)
print("Verified")

if checkOnly {
    if !stale.isEmpty { fail("stale: \(stale.joined(separator: ", ")) (run: swift run compress)") }
    print("Up to date")
} else {
    for name in stale {
        try Data(bytes[name]!).write(to: resourcesDir.appendingPathComponent(name))
        print("Wrote \(name)")
    }
}
