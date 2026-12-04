import Foundation

extension LeanParser {
    private static let klibCompatibilityEntry = featureSymbol(
        "kswiftk_lean_parser_klib_compatibility", as: WordPlan.self
    )

    enum KlibCompatibilityDecision {
        case supported
        case missingAbi
        case invalidAbi
        case unsupportedAbi
        case unsupportedSignatures
    }

    /// Evaluates the raw `abi_version` and `ir_signature_versions` manifest strings
    /// through the bundled Lean implementation. Strings cross the word-plan ABI as
    /// UTF-16 code units behind presence and length headers.
    static func klibCompatibility(abiVersion: String?, irSignatureVersions: String?) -> KlibCompatibilityDecision {
        guard let plan = klibCompatibilityEntry else {
            preconditionFailure("Lean Klib compatibility evaluation is unavailable")
        }
        var input: [UInt64] = []
        appendManifestString(abiVersion, to: &input)
        appendManifestString(irSignatureVersions, to: &input)
        var output = [UInt64](repeating: 0, count: 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max else {
            preconditionFailure("Lean Klib compatibility evaluation did not return a valid result")
        }
        switch (written, output[0], output[1]) {
        case (1, 0, _): return .supported
        case (2, 1, 1): return .missingAbi
        case (2, 1, 2): return .invalidAbi
        case (2, 1, 3): return .unsupportedAbi
        case (2, 1, 4): return .unsupportedSignatures
        default:
            preconditionFailure("Lean Klib compatibility evaluation returned an invalid decision")
        }
    }

    private static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }
}
