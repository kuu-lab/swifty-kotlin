#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ContentAddressedKeyLeanParityTests {
    @Test(arguments: [
        [],
        [""],
        ["", "", ""],
        ["", "a", "", "b", ""],
        [":", "12:34", "000", "9:"],
        ["ab", "c"],
        ["a", "bc"],
        ["bc", "a"],
        ["é", "e\u{301}"],
        ["日本語", "👩🏽‍💻", "\u{0}:\u{0}"],
        [String(repeating: "a", count: 9), String(repeating: "a", count: 10)],
        [String(repeating: "a", count: 99), String(repeating: "a", count: 100)],
        ["start", String(repeating: "🔑:0\u{0}", count: 300_000), "", "end"],
        Array(repeating: "", count: 10_000),
    ] as [[String]])
    func matchesLegacyMaterialAndKey(parts: [String]) {
        var legacyMaterial = Data()
        for part in parts {
            let bytes = Data(part.utf8)
            legacyMaterial.append(Data("\(bytes.count):".utf8))
            legacyMaterial.append(bytes)
        }

        #expect(LeanParser.contentAddressedKeyMaterial(parts) == legacyMaterial)
        #expect(ContentAddressedStore.makeKey(parts: parts) == FileFingerprint.sha256Hex(legacyMaterial))
    }

    @Test
    func countsUTF8BytesAndPreservesEmptyPartsAndOrder() {
        let material = LeanParser.contentAddressedKeyMaterial(["", "é", "2:", "", "😀"])
        #expect(material == Data("0:2:é2:2:0:4:😀".utf8))
    }
}
#endif
