@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibCompatibilityLeanParityTests {
    @Test
    func compatibilityMatchesLegacySwiftAcrossManifestMatrix() throws {
        let abiCases: [String?] = [
            nil, "", "2.3.0", "2.4.0", "2.3", "2.4", "2.2.0", "2.4.1", "2.5.0",
            "1.201.0", "3.0.0", "2.4.", "2..4.0", "-2.4.0", "2.-4.0", "2.4.bad",
            "2.4.0-dev", "2.4.99999999999999999999999", "02.003.000", "2.4.00",
        ]
        let signatureCases: [String?] = [
            nil, "", "1", "2", "3", "0", "1,2", "2,3", "3,4", "1,bad", "-1",
            "99999999999999999999999", ",1,", "1,,2", "1 2", "01", "1\t2",
        ]
        for abi in abiCases {
            for signatures in signatureCases {
                var lines = ["unique_name=demo"]
                if let abi { lines.append("abi_version=\(abi)") }
                if let signatures { lines.append("ir_signature_versions=\(signatures)") }
                let manifest = try KlibManifest(contents: lines.joined(separator: "\n"))
                let expected = LegacyKlibCompatibility.evaluate(
                    uniqueName: "demo", abiVersion: abi, irSignatureVersions: signatures
                )
                #expect(
                    manifest.compatibility == expected,
                    "abi=\(String(reflecting: abi)) signatures=\(String(reflecting: signatures))"
                )
            }
        }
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

/// The pre-migration Swift decision procedure, kept independent of the Lean result
/// for differential coverage of boundary, overflow, and mixed-version cases.
private enum LegacyKlibCompatibility {
    struct Version: Comparable, CustomStringConvertible {
        let major: Int
        let minor: Int
        let patch: Int

        init?(_ string: String) {
            let parts = string.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard (2 ... 3).contains(parts.count),
                  Self.isDecimal(parts[0]), Self.isDecimal(parts[1]),
                  let major = Int(parts[0]),
                  let minor = Int(parts[1])
            else { return nil }
            let patchField = parts.count > 2 ? parts[2] : "0"
            let digits = patchField.prefix(while: { $0.isASCII && $0.isNumber })
            let suffix = patchField.dropFirst(digits.count)
            guard !digits.isEmpty, let patch = Int(digits), suffix.isEmpty else { return nil }
            self.major = major
            self.minor = minor
            self.patch = patch
        }

        private static func isDecimal(_ string: String) -> Bool {
            !string.isEmpty && string.allSatisfy { $0.isASCII && $0.isNumber }
        }

        static func < (lhs: Version, rhs: Version) -> Bool {
            (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }

        var description: String { "\(major).\(minor).\(patch)" }
    }

    static func evaluate(uniqueName: String, abiVersion rawAbi: String?, irSignatureVersions rawSignatures: String?) -> KlibManifest.Compatibility {
        guard let abiVersion = rawAbi.flatMap({ Version($0) }) else {
            return .unsupported(reason: rawAbi == nil
                ? "manifest is missing 'abi_version'"
                : "manifest has invalid 'abi_version': \(rawAbi ?? "")")
        }
        guard abiVersion >= Version("2.3.0")!, abiVersion <= Version("2.4.0")! else {
            return .unsupported(
                reason: "klib '\(uniqueName)' has unsupported abi_version \(abiVersion) (supported: 2.3.0 through 2.4.0)"
            )
        }
        let signatureTokens = (rawSignatures ?? "1")
            .split(whereSeparator: { $0 == "," || $0 == " " })
        let signatureVersions = Set(signatureTokens.compactMap { Int($0) })
        guard !signatureTokens.isEmpty,
              signatureTokens.allSatisfy({ token in
                  !token.isEmpty && token.allSatisfy { $0.isASCII && $0.isNumber } && Int(token) != nil
              }), !signatureVersions.isDisjoint(with: [1, 2]) else {
            return .unsupported(
                reason: "klib '\(uniqueName)' has no supported IR signature version (supported: 1,2; ir_signature_versions=\(rawSignatures ?? ""))"
            )
        }
        return .supported
    }
}
