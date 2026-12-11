import Foundation

struct JVMStaticMemberBridgeCandidate: Equatable {
    let hasSymbol: Bool
    let modifierBits: UInt64
    let isSuspend: Bool
    let resultIsUnit: Bool
    let annotations: [String]
}

struct JVMStaticMemberBridgePolicy: Equatable {
    let generatesBridge: Bool
    let access: UInt16
    let isSuspend: Bool
    let resultIsUnit: Bool
    let isJvmSynthetic: Bool
    let isSynthetic: Bool
    let isMetadataHidden: Bool
    let checksParameters: Bool
}

extension LeanParser {
    private static func appendJVMStaticMemberU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendJVMStaticMemberString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendJVMStaticMemberU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendJVMStaticMemberBool(_ bytes: inout [UInt8], _ value: Bool) {
        appendJVMStaticMemberU64(&bytes, value ? 1 : 0)
    }

    /// Plans companion `@JvmStatic` bridges in candidate order. Each output row
    /// is `[generate, access, suspend, unit, user-synthetic, compiler-synthetic,
    /// metadata-hidden, checks-parameters]`.
    static func jvmStaticMemberBridgePolicies(
        ownerIsInterface: Bool,
        candidates: [JVMStaticMemberBridgeCandidate]
    ) -> [JVMStaticMemberBridgePolicy]? {
        var input: [UInt8] = []
        appendJVMStaticMemberU64(&input, UInt64(candidates.count))
        appendJVMStaticMemberBool(&input, ownerIsInterface)
        for candidate in candidates {
            appendJVMStaticMemberBool(&input, candidate.hasSymbol)
            appendJVMStaticMemberU64(&input, candidate.modifierBits)
            appendJVMStaticMemberBool(&input, candidate.isSuspend)
            appendJVMStaticMemberBool(&input, candidate.resultIsUnit)
            appendJVMStaticMemberU64(&input, UInt64(candidate.annotations.count))
            for annotation in candidate.annotations {
                appendJVMStaticMemberString(&input, annotation)
            }
        }

        guard let result = runScan(JVMStaticMembersInput(bytes: input), capacityBoost: candidates.count * 8 + 1),
              let count = result.words.first,
              count == UInt64(candidates.count),
              result.words.count == 1 + candidates.count * 8
        else { return nil }

        func boolean(_ word: UInt64) -> Bool? {
            return switch word {
            case 0: false
            case 1: true
            default: nil
            }
        }

        var policies: [JVMStaticMemberBridgePolicy] = []
        policies.reserveCapacity(candidates.count)
        for (index, candidate) in candidates.enumerated() {
            let offset = 1 + index * 8
            let row = Array(result.words[offset ..< offset + 8])
            guard let generatesBridge = boolean(row[0]),
                  let isSuspend = boolean(row[2]),
                  let resultIsUnit = boolean(row[3]),
                  let isJvmSynthetic = boolean(row[4]),
                  let isSynthetic = boolean(row[5]),
                  let isMetadataHidden = boolean(row[6]),
                  let checksParameters = boolean(row[7]),
                  row[1] <= UInt64(UInt16.max),
                  isSuspend == candidate.isSuspend,
                  resultIsUnit == candidate.resultIsUnit,
                  !isSynthetic,
                  isMetadataHidden,
                  !checksParameters,
                  (!isJvmSynthetic || row[1] & 0x1000 != 0)
            else { return nil }
            policies.append(JVMStaticMemberBridgePolicy(
                generatesBridge: generatesBridge,
                access: UInt16(row[1]),
                isSuspend: isSuspend,
                resultIsUnit: resultIsUnit,
                isJvmSynthetic: isJvmSynthetic,
                isSynthetic: isSynthetic,
                isMetadataHidden: isMetadataHidden,
                checksParameters: checksParameters
            ))
        }
        return policies
    }
}
