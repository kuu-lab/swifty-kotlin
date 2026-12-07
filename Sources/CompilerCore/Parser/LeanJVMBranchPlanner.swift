package enum LeanJVMBranchPlanner {
    package enum Failure: Error {
        case invalidBranch
        case unavailable
    }

    private static let inverseBinding = JVMInverseBranchScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func inverseOpcode(_ opcode: UInt8) -> Result<UInt8, Failure> {
        guard let inverse = inverseBinding?.call(JVMInverseBranchInput(opcode: opcode))?.inverse else {
            return .failure(.unavailable)
        }
        return inverse == 0 ? .failure(.invalidBranch) : .success(inverse)
    }

    package static func operand(codeSize: Int, opcodePC: Int, targetPC: Int?, wide: Bool) -> Result<UInt32, Failure> {
        guard let codeSize = UInt64(exactly: codeSize), let opcodePC = UInt64(exactly: opcodePC) else {
            return .failure(.invalidBranch)
        }
        let targetPC = targetPC.flatMap { UInt64(exactly: $0) }
        guard let encoded = LeanParser.jvmBranchPatch(
            codeSize: codeSize, opcodePC: opcodePC, targetPC: targetPC ?? UInt64.max, wide: wide
        ) else {
            return .failure(.unavailable)
        }
        if encoded == UInt64(UInt32.max) + 1 { return .failure(.invalidBranch) }
        guard let operand = UInt32(exactly: encoded) else { return .failure(.unavailable) }
        return .success(operand)
    }
}
