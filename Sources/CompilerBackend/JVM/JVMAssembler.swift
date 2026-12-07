import CompilerCore
import Foundation

struct JVMAssembler {
    var code = JVMBytes()
    var labels: [Int: Int] = [:]
    var frames: Set<Int> = []
    private var fixups: [(offset: Int, target: Int)] = []
    private var shortFixups: [(offset: Int, target: Int)] = []
    private var nextInternalLabel = -1

    mutating func freshLabel() -> Int { defer { nextInternalLabel -= 1 }; return nextInternalLabel }
    mutating func mark(_ label: Int) {
        labels[label] = code.data.count
        frames.insert(code.data.count)
    }
    mutating func jump(_ label: Int) {
        let offset = code.data.count
        code.u1(0xC8); code.u4(0)
        fixups.append((offset, label))
    }
    mutating func branch(_ opcode: UInt8, to label: Int) throws {
        let inverse: UInt8
        switch LeanJVMBranchPlanner.inverseOpcode(opcode) {
        case let .success(value): inverse = value
        case .failure(.invalidBranch): throw JVMEmissionError.limit("Unsupported JVM conditional opcode.")
        case .failure(.unavailable): throw JVMEmissionError.limit("Lean JVM branch planner is unavailable.")
        }
        code.u1(inverse); code.u2(8); jump(label)
        let skip = freshLabel(); mark(skip)
    }
    mutating func shortBranch(_ opcode: UInt8, to label: Int) {
        let offset = code.data.count
        code.u1(opcode); code.u2(0); shortFixups.append((offset, label))
    }
    mutating func finish() throws -> Data {
        guard code.data.count <= 65_535 else { throw JVMEmissionError.limit("JVM method bytecode exceeds 65535 bytes.") }
        for fixup in fixups {
            let operand = try plannedOperand(at: fixup.offset, label: fixup.target, wide: true)
            writeOperand(operand, after: fixup.offset)
        }
        for fixup in shortFixups {
            let operand = try plannedOperand(at: fixup.offset, label: fixup.target, wide: false)
            writeOperand(UInt16(operand), after: fixup.offset)
        }
        return code.data
    }

    private func plannedOperand(at offset: Int, label: Int, wide: Bool) throws -> UInt32 {
        switch LeanJVMBranchPlanner.operand(codeSize: code.data.count, opcodePC: offset, targetPC: labels[label], wide: wide) {
        case let .success(operand):
            return operand
        case .failure(.invalidBranch):
            throw JVMEmissionError.limit(wide ? "JVM branch target is missing or outside method code."
                : "JVM inline default expression exceeds the branch limit.")
        case .failure(.unavailable):
            throw JVMEmissionError.limit("Lean JVM branch patch planner is unavailable.")
        }
    }

    private mutating func writeOperand<T: FixedWidthInteger>(_ operand: T, after offset: Int) {
        withUnsafeBytes(of: operand.bigEndian) { bytes in
            for (index, byte) in bytes.enumerated() {
                code.data[offset + 1 + index] = byte
            }
        }
    }
}
