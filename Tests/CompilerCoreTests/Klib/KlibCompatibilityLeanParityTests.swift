@testable import CompilerCore
import Testing

@Suite
struct KlibCompatibilityLeanParityTests {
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
