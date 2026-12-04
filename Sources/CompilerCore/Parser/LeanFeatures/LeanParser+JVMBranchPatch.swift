import Foundation

extension LeanParser {
    static func jvmBranchPatch(codeSize: UInt64, opcodePC: UInt64, targetPC: UInt64, wide: Bool) -> UInt64? {
        runWordBatch([JVMBranchPatchInput(
            codeSize: codeSize, opcodePC: opcodePC, targetPC: targetPC, wide: wide ? 1 : 0
        )])?.first?.operand
    }
}
