//
//  ENSNormalizeTests.swift
//  ENSNormalizeTests
//
//  Created by raffy.eth on 8/23/25.
//

import Foundation
import Testing

@testable import ENSNormalize

let ens = ENSIP15.shared

func normalize(_ name: String) -> Result<String, NormError> {
    Result { () throws(NormError) in try name.ensNormalized() }
}

@Suite("Conformance")
struct Conformance {

    @Test("Unicode Normalization Tests (nf-tests.json)")
    func nf() throws {
        let tests = try JSONDecoder().decode(
            [String: [[String]]].self,
            from: Data(contentsOf: Fixtures.url("nf-tests"))
        )
        for (section, tests) in tests {
            for test in tests {
                let input = explode(test[0])
                let nfd = explode(test[1])
                let nfc = explode(test[2])
                #expect(ens.nf.D(input) == nfd, "NFD \(section): \(toHexSequence(input))")
                #expect(ens.nf.C(input) == nfc, "NFC \(section): \(toHexSequence(input))")
            }
        }
    }

    @Test("ENSIP-15 Validation Tests (tests.json)")
    func validation() {
        #expect(Fixtures.tests.count > 40000)
        for test in Fixtures.tests {
            let name = Fixtures.codepoints(test.name)
            let norm0 = Fixtures.codepoints(test.norm ?? test.name)
            do {
                let norm = try ens.normalize(name)
                #expect(
                    test.error != true && norm == norm0,
                    "[\(toHexSequence(name))] Expect[\(test.error == true ? "error" : toHexSequence(norm0))] Got[\(toHexSequence(norm))]"
                )
            } catch {
                #expect(
                    test.error == true,
                    "[\(toHexSequence(name))] Expect[\(toHexSequence(norm0))] Got[\(error)]"
                )
            }
        }
    }

    @Test("Error messages match the reference implementation (messages.json)")
    func messages() {
        #expect(!Fixtures.messages.isEmpty)
        for test in Fixtures.messages {
            let name = Fixtures.codepoints(test.name)
            do {
                let norm = try ens.normalize(name)
                Issue.record("[\(toHexSequence(name))] Expect[\(test.error)] Got[\(toHexSequence(norm))]")
            } catch {
                #expect(error.message == test.error, "[\(toHexSequence(name))]")
            }
        }
    }

}

@Suite("API")
struct API {

    @Test func readme() throws {
        #expect(try "RaFFY🚴‍♂️.eTh".ensNormalized() == "raffy\u{1F6B4}\u{200D}\u{2642}.eth")
        #expect(try "1⃣2⃣.eth".ensBeautified() == "1\u{FE0F}\u{20E3}2\u{FE0F}\u{20E3}.eth")
        #expect(ENSIP15.shared.nf.C([0x65, 0x300]) == [0xE8])
        #expect(ENSIP15.shared.nf.D([0xE8]) == [0x65, 0x300])
    }

    @Test func properties() {
        #expect(ens.shouldEscape.contains(0x202E))
        #expect(ens.combiningMarks.contains(0x20E3))
        #expect(ens.nf.unicodeVersion == "18.0.0")
        #expect(ens.groups.first?.name == "Common")
    }

    @Test func empty() throws {
        #expect(try "".ensNormalized() == "")
        #expect(normalize(".") == .failure(.emptyLabel))
        #expect(normalize("a..b") == .failure(.emptyLabel))
    }

    @Test func safeCodepoint() {
        #expect(ens.safeCodepoint(0x61) == "\"a\"\u{200E} {61}")
        #expect(ens.safeCodepoint(0x303) == "\"\u{25CC}\u{303}\"\u{200E} {303}")
        #expect(ens.safeCodepoint(0xFE0F) == "{FE0F}")
        #expect(ens.safeCodepoint(0xD900) == "{D900}")  // not a scalar
    }

    @Test func safeImplode() {
        #expect(ens.safeImplode(explode("abc")) == "abc")
        #expect(ens.safeImplode([0x303, 0x61]) == "\u{25CC}\u{303}a")
        #expect(ens.safeImplode([0x61, 0x202E, 0x62]) == "a{202E}b")
        #expect(ens.safeImplode(explode("abcdefgh"), max: 4) == "ab…gh")
    }

    @Test func fragments() throws {
        func f(_ name: String, decompose: Bool = false) throws -> String {
            #expect(throws: NormError.self) { try name.ensNormalized() }
            return try ENSIP15.normalizeFragment(name, decompose: decompose)
        }
        #expect(try f("AB--") == "ab--")
        #expect(try f("z\u{303}") == "z̃")
        #expect(try f("\u{3BF}\u{43E}") == "οо")
        #expect(try f("\u{E8}_a", decompose: true) == "e\u{300}_a")
    }

    @Test func unrepresentable() {
        #expect(throws: NormError.disallowedCharacter("{D900}", 0xD900)) {
            try ens.normalize([0x61, 0xD900, 0x7A])
        }
    }

    @Test func emoji() {
        let seq = ens.emojis.first { $0.hasZWJ }!
        #expect(seq.isMangled == seq.beautified.contains(0xFE0F))
        #expect(seq.description == seq.beautifiedForm)
    }

    @Test(arguments: [
        ("a", "ASCII"),
        ("💩", "Emoji"),
        ("€100", "Common"),
        ("💎100", "Common"),
        ("ξ", "Common"),
        ("café", "Latin"),
        ("ξένος", "Greek"),
        ("ㄅㄆ", "Restricted[Bopo]"),
    ])
    func labelType(label: String, type: String) throws {
        #expect(try ens.group(ofLabel: label).description == type)
    }

}

@Suite("Unicode 18")
struct Unicode18 {

    // https://github.com/adraffy/ens-normalize-derive/blob/main/docs/implementers.md
    @Test(arguments: [
        // 2. combining mark base
        ("ب-ًب", "illegal placement: combining mark on non-Arabic: \"- + ◌ً\""),
        ("א₪ּ", "illegal placement: combining mark on non-Hebrew: \"₪ + ◌ּ\""),
        ("ก฿ั", "illegal placement: combining mark on non-Thai: \"฿ + ◌ั\""),
        // 3. unsupported combining mark
        ("x̂", "illegal placement: unsupported combining mark: \"x + ◌̂\""),
        ("İzmir", "illegal placement: unsupported combining mark: \"i + ◌̇\""),
        // Common is first
        ("$٠٠", "illegal mixture: Common + Arabic \"٠\"\u{200E} {660}"),
        // smaller wholes
        ("α∞", "whole-script confusable: Greek/Latin"),
    ])
    func messages(name: String, message: String) {
        #expect(throws: NormError.self) { try name.ensNormalized() }
        do {
            _ = try name.ensNormalized()
        } catch {
            #expect(error.message == message)
        }
    }

    @Test func beautifyXi() throws {
        // ξ => Ξ unless the label is Greek
        #expect(try "ξ.λξ.ξ1".ensBeautified() == "Ξ.λξ.Ξ1")
        #expect(try "ξ.λξ.ξ1".ensNormalized() == "ξ.λξ.ξ1")
    }

    @Test func excessiveNSM() {
        let name = "\u{0627}\u{064B}\u{064C}\u{064D}\u{064E}\u{064F}"  // alef + 5 marks
        if case .failure(let error) = normalize(name) {
            #expect(error.message.hasPrefix("excessive non-spacing marks: \""))
            #expect(error.message.hasSuffix(" (5/4)"))
        } else {
            Issue.record("expected error")
        }
    }

}
