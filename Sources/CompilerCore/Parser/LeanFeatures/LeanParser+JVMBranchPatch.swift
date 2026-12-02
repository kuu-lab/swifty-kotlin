import Foundation

extension LeanParser {
    private static let computeJVMBranchPatchEntry = featureSymbol("kswiftk_lean_parser_jvm_branch_patch", as: ComputeJVMBranchPatch.self)

    private typealias ComputeJVMBranchPatch = @convention(c) (UInt64, UInt64, UInt64, UInt8) -> UInt64

    static func jvmBranchPatch(codeSize: UInt64, opcodePC: UInt64, targetPC: UInt64, wide: Bool) -> UInt64? {
        computeJVMBranchPatchEntry?(codeSize, opcodePC, targetPC, wide ? 1 : 0)
    }
}
