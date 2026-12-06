import Foundation

extension LeanParser {
    enum KlibCompatibilityDecision {
        case supported
        case missingAbi
        case invalidAbi
        case unsupportedAbi
        case unsupportedSignatures
    }

    static func klibCompatibility(abiVersion: String?, irSignatureVersions: String?) -> KlibCompatibilityDecision {
        var input: [UInt64] = []
        appendManifestString(abiVersion, to: &input)
        appendManifestString(irSignatureVersions, to: &input)
        guard let result = runScan(KlibCompatibilityInput(words: input)) else {
            preconditionFailure("Lean Klib compatibility evaluation is unavailable")
        }
        switch (result.status, result.reason) {
        case (0, _): return .supported
        case (1, 1): return .missingAbi
        case (1, 2): return .invalidAbi
        case (1, 3): return .unsupportedAbi
        case (1, 4): return .unsupportedSignatures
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
