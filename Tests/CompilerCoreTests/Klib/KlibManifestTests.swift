@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibManifestTests {

    @Test
    func listFieldsDistinguishAbsentAndEmptyAndKeepLastOccurrence() throws {
        let absent = try KlibManifest(contents: "unique_name=base")
        #expect(absent.irSignatureVersions == [1])
        #expect(absent.depends.isEmpty)
        let empty = try KlibManifest(contents: """
        unique_name=empty
        ir_signature_versions=2
        ir_signature_versions=, ,
        depends=first
        depends=
        """)
        #expect(empty.irSignatureVersions.isEmpty)
        #expect(empty.depends.isEmpty)
    }

    @Test
    func signatureFieldsAcceptSignedIntBoundsAndDropInvalidTokens() throws {
        let manifest = try KlibManifest(contents: """
        unique_name=bounds
        ir_signature_versions=, +02,2,-03,0,-0,+,-,1x,5\\t6,9223372036854775807,-9223372036854775808,9223372036854775808,-9223372036854775809
        """)
        #expect(manifest.irSignatureVersions == [2, -3, 0, Int.min, Int.max])
    }

    @Test
    func dependenciesPreserveOrderDuplicatesAndGraphemeClusters() throws {
        let manifest = try KlibManifest(contents: """
        unique_name=unicode
        depends=,,alpha, beta  alpha,東京,foo\\tbar,abc,\u{301}def,😀
        """)
        #expect(manifest.depends == ["alpha", "beta", "alpha", "東京", "foo\tbar", "abc,\u{301}def", "😀"])
    }

    @Test
    func propertiesParseBasicForms() throws {
        let pairs = try JavaProperties.parse("""
        # comment line
        ! bang comment
          unique_name = demo
        abi_version=2.4.0
        compiler_version:2.4.20
        depends=stdlib kotlinx\\ serialization
        """)
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["unique_name"] == "demo")
        #expect(dict["abi_version"] == "2.4.0")
        #expect(dict["compiler_version"] == "2.4.20")
        #expect(dict["depends"] == "stdlib kotlinx\\ serialization".replacingOccurrences(of: "\\", with: ""))
    }

    @Test
    func propertiesParseContinuationAndEscapes() throws {
        let pairs = try JavaProperties.parse("key=one\\\n  two\nesc=a\\tb\\tc=\\u0041")
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["key"] == "onetwo")
        #expect(dict["esc"] == "a\tb\tc=A")
    }

    @Test
    func propertiesDuplicateKeysKeepLastAndOccurrenceOrder() throws {
        let pairs = try JavaProperties.parse("a=1\na=2\n")
        #expect(pairs.map { $0.key } == ["a", "a"])
        #expect(pairs.map { $0.value } == ["1", "2"])
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["a"] == "2")
    }

    @Test
    func propertiesContinuationKeepsCommentMarkersAsData() throws {
        let pairs = try JavaProperties.parse("key=one\\\n  #continued\nnext=ok")
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["key"] == "one#continued")
        #expect(dict["next"] == "ok")
    }

    @Test
    func propertiesParseCRLFAndLoneCRPhysicalLines() throws {
        let pairs = try JavaProperties.parse("a=one\r\nb:two\rc three\r")
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["a"] == "one")
        #expect(dict["b"] == "two")
        #expect(dict["c"] == "three")
    }

    @Test
    func propertiesEscapedDelimitersRemainInKeys() throws {
        let pairs = try JavaProperties.parse(#"a\=b=c"# + "\n" + #"x\:y=z"# + "\n" + #"p\ q=r"#)
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["a=b"] == "c")
        #expect(dict["x:y"] == "z")
        #expect(dict["p q"] == "r")
    }

    @Test
    func manifestRequiresUniqueName() {
        #expect(throws: KlibFormatError.missingManifestKey("unique_name")) {
            _ = try KlibManifest(contents: "abi_version=2.3.0\n")
        }
    }

    @Test
    func manifestParsesVersionsAndDepends() throws {
        let manifest = try KlibManifest(contents: """
        unique_name=demo
        abi_version=2.3.0
        compiler_version=2.3.10
        metadata_version=2.3.0
        ir_signature_versions=1,2
        depends=kotlin kotlinx.coroutines
        library_version=1.0
        builtins_platform=NATIVE
        """)
        #expect(manifest.uniqueName == "demo")
        #expect(manifest.abiVersion == KlibManifest.Version("2.3.0"))
        #expect(manifest.compilerVersion == KlibManifest.Version("2.3.10"))
        #expect(manifest.metadataVersion == KlibManifest.Version("2.3.0"))
        #expect(manifest.irSignatureVersions == [1, 2])
        #expect(manifest.depends == ["kotlin", "kotlinx.coroutines"])
        #expect(manifest.libraryVersion == "1.0")
        #expect(manifest.builtinsPlatform == "NATIVE")
        #expect(manifest.compatibility == .supported)
    }

    @Test
    func manifestCompilerVersionToleratesDevSuffix() throws {
        let manifest = try KlibManifest(contents: "unique_name=d\ncompiler_version=2.4.20-dev-7885\n")
        #expect(manifest.compilerVersion == KlibManifest.Version("2.4.20"))
    }

    @Test
    func compatibilitySupportedAbi() throws {
        let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=2.3.0\nir_signature_versions=1\n")
        #expect(manifest.compatibility == .supported)
    }

    @Test
    func compatibilitySupportsLatestCompilerAbi() throws {
        let manifest = try KlibManifest(contents: "unique_name=d\ncompiler_version=2.4.21\nabi_version=2.4.0\nir_signature_versions=1,2\n")
        #expect(manifest.compatibility == .supported)
    }

    @Test
    func compatibilityRejectsForeignAbi() throws {
        for abi in ["1.201.0", "2.2.0", "2.4.1", "2.5.0", "3.0.0"] {
            let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=\(abi)\nir_signature_versions=1\n")
            guard case .unsupported = manifest.compatibility else {
                Issue.record("expected unsupported for abi \(abi), got \(manifest.compatibility)")
                continue
            }
        }
    }

    @Test
    func compatibilityRejectsMissingAbi() throws {
        let manifest = try KlibManifest(contents: "unique_name=d\n")
        guard case .unsupported(let reason) = manifest.compatibility else {
            Issue.record("expected unsupported, got \(manifest.compatibility)")
            return
        }
        #expect(reason.contains("abi_version"))
    }

    @Test(arguments: ["2.3.0", "2.4.0"])
    func compatibilityRejectsInvalidSignaturesOnEveryAbi(abi: String) throws {
        for signatures in ["", "3", "0", "1,bad", "-1", "99999999999999999999999"] {
            let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=\(abi)\nir_signature_versions=\(signatures)\n")
            guard case .unsupported = manifest.compatibility else {
                Issue.record("expected unsupported for signatures '\(signatures)', got \(manifest.compatibility)")
                continue
            }
        }
    }

    @Test(arguments: ["1", "2", "1,2", "2,3"])
    func compatibilityAcceptsKnownSignatureVersions(signatures: String) throws {
        let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=2.4.0\nir_signature_versions=\(signatures)\n")
        #expect(manifest.compatibility == .supported)
    }

    @Test
    func absentSignaturePropertyDefaultsToV1() throws {
        let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=2.4.0\n")
        #expect(manifest.irSignatureVersions == [1])
        #expect(manifest.compatibility == .supported)
    }

    @Test(arguments: ["2..4.0", "-2.4.0", "2.-4.0", "2.4.bad", "2.4.", "2.4.0-dev", "2.4.99999999999999999999999"])
    func rejectsMalformedAbiVersions(abi: String) throws {
        let manifest = try KlibManifest(contents: "unique_name=d\nabi_version=\(abi)\nir_signature_versions=1\n")
        guard case .unsupported(let reason) = manifest.compatibility else {
            Issue.record("accepted malformed ABI: \(abi)")
            return
        }
        #expect(reason.contains("abi_version"))
    }

    @Test
    func propertiesPreserveValueDelimitersAndCarriageReturnLines() throws {
        let pairs = try JavaProperties.parse("a==one\rb : :two\rc three\r")
        let dict = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        #expect(dict["a"] == "=one")
        #expect(dict["b"] == ":two")
        #expect(dict["c"] == "three")
    }

    @Test
    func propertiesDecodeSurrogatePairs() throws {
        let pairs = try JavaProperties.parse(#"name=\uD83D\uDE00"#)
        #expect(pairs.first?.value == "😀")
    }

    @Test(arguments: [#"name=\u"#, #"name=\u1"#, #"name=\u12"#, #"name=\u123"#, #"name=\uZZZZ"#])
    func propertiesRejectMalformedUnicodeEscapes(text: String) {
        #expect(throws: KlibFormatError.self) { _ = try JavaProperties.parse(text) }
    }

    @Test
    func compatibilityPreservesDiagnosticOrder() throws {
        let missing = try KlibManifest(contents: "unique_name=d\nir_signature_versions=bad\n")
        #expect(missing.compatibility == .unsupported(reason: "manifest is missing 'abi_version'"))

        let invalid = try KlibManifest(contents: "unique_name=d\nabi_version=bad\nir_signature_versions=bad\n")
        #expect(invalid.compatibility == .unsupported(reason: "manifest has invalid 'abi_version': bad"))

        let outOfRange = try KlibManifest(contents: "unique_name=d\nabi_version=2.4.1\nir_signature_versions=bad\n")
        #expect(outOfRange.compatibility == .unsupported(
            reason: "klib 'd' has unsupported abi_version 2.4.1 (supported: 2.3.0 through 2.4.0)"
        ))

        let signatures = try KlibManifest(contents: "unique_name=d\nabi_version=2.4.0\nir_signature_versions=bad\n")
        #expect(signatures.compatibility == .unsupported(
            reason: "klib 'd' has no supported IR signature version (supported: 1,2; ir_signature_versions=bad)"
        ))
    }
}
