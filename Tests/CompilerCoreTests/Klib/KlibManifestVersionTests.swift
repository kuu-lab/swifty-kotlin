@testable import CompilerCore
import Testing

@Suite
struct KlibManifestVersionTests {
    @Test
    func parsesBoundedDecimalComponents() {
        let maximum = String(Int.max)
        let leadingZeroes = String(repeating: "0", count: 4096)
        let cases = [
            ("2.4", "2.4.0"),
            ("002.004.020", "2.4.20"),
            ("\(maximum).\(maximum).\(maximum)", "\(maximum).\(maximum).\(maximum)"),
            ("\(leadingZeroes)2.\(leadingZeroes)4.\(leadingZeroes)20", "2.4.20"),
        ]
        for (input, expected) in cases {
            #expect(KlibManifest.Version(input)?.description == expected)
            #expect(KlibManifest.Version(input, allowsSuffix: true)?.description == expected)
        }
    }

    @Test
    func allowsSignedPatchSuffixesOnlyInSuffixMode() {
        let inputs = [
            "2.4.20-",
            "2.4.20+",
            "2.4.20-RC2",
            "2.4.20+日本語🚀",
            "2.4.20-\u{0000}",
            "2.4.20-RC.\u{0301}2",
            "2.4.20-RC\u{0600}.2",
        ]
        for input in inputs {
            #expect(KlibManifest.Version(input) == nil)
            #expect(KlibManifest.Version(input, allowsSuffix: true)?.description == "2.4.20")
        }
    }

    @Test
    func rejectsOverflowAndMalformedVersionGraphemes() {
        let overflow = String(UInt64(Int.max) + 1)
        let inputs = [
            "", "2", ".4", "2.", ".4.20", "2..20", "2.4.", "2.4.20.1",
            "\(overflow).4.20", "2.\(overflow).20", "2.4.\(overflow)", "2.4.\(overflow)-RC",
            "2.4-RC", "2.4.-20", "2.4.20rc", "2.4.20-RC.2",
            "２.4.20", "2.٤.20", "2.4.²", "2.4.20\u{0301}", "2.4.2\u{FE0F}\u{20E3}",
            "2.\u{0301}4.20", "2.4.20-\u{0301}RC", "2.4.20+\u{FE0F}build",
        ]
        for input in inputs {
            #expect(KlibManifest.Version(input) == nil)
            #expect(KlibManifest.Version(input, allowsSuffix: true) == nil)
        }
    }

    @Test
    func manifestAppliesSuffixPolicyByVersionField() throws {
        let manifest = try KlibManifest(contents: """
        unique_name=demo
        compiler_version=002.004.020-RC
        abi_version=2.4
        metadata_version=2.4.20-RC
        """)
        #expect(manifest.compilerVersion?.description == "2.4.20")
        #expect(manifest.abiVersion?.description == "2.4.0")
        #expect(manifest.metadataVersion == nil)
        #expect(manifest.compatibility == .supported)
    }
}
