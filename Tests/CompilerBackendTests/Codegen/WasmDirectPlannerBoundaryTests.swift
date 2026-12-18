@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct WasmDispatcherBlockPlannerTests {
    private static let operand = KIRExprID(rawValue: 0)

    @Test
    func emptyBodyHasNoBlocks() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([])
        #expect(plan.blocks.isEmpty)
        #expect(plan.blockByLabel.isEmpty)
    }

    @Test
    func duplicateLabelsStartBlocksAndBranchesUseTheFirstDefinition() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([
            .jump(.min), .nop, .label(.min), .label(.max), .label(.min), .jump(.max),
        ])

        #expect(plan.blocks == [0..<1, 1..<2, 2..<3, 3..<4, 4..<6])
        #expect(plan.blockByLabel == [Int32.min: 2, Int32.max: 3])
    }

    @Test(arguments: [
        KIRInstruction.jump(0),
        .jumpIfEqual(lhs: operand, rhs: operand, target: 0),
        .jumpIfNotNull(value: operand, target: 0),
        .rethrow(value: operand),
        .returnUnit,
        .returnValue(operand),
        .nonLocalReturn(nil),
        .resumeNonLocalReturn(operand),
    ])
    func terminatorsCloseTheirBlock(_ terminator: KIRInstruction) throws {
        let plan = try LeanWasmDispatcherPlanner.plan([.nop, terminator, .nop, terminator])
        #expect(plan.blocks == [0..<2, 2..<4])
        #expect(plan.blockByLabel.isEmpty)
    }

    @Test
    func conditionalReturnStaysInsideTheBlock() throws {
        let plan = try LeanWasmDispatcherPlanner.plan([
            .returnIfEqual(lhs: Self.operand, rhs: Self.operand), .nop,
        ])
        #expect(plan.blocks == [0..<2])
    }

    @Test
    func denseLabelTableFitsTheBridgeOutput() throws {
        let labels = (0..<128).map(Int32.init)
        let plan = try LeanWasmDispatcherPlanner.plan(labels.map(KIRInstruction.label))
        #expect(plan.blocks == labels.indices.map { $0..<($0 + 1) })
        #expect(plan.blockByLabel == Dictionary(uniqueKeysWithValues: labels.enumerated().map { ($1, $0) }))
    }
}

struct WasmLEB128Tests {
    private func requireLeanEncoders() throws {
        try #require(LeanLEB128Encoder.unsigned(0) != nil, "Unsigned Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
        try #require(LeanLEB128Encoder.signed(0) != nil, "Signed Wasm LEB128 requires Lean. Rebuild it with Scripts/build_lean.sh.")
    }

    @Test
    func wasmCodeUsesCommonEncoderForInstructionImmediates() throws {
        try requireLeanEncoders()

        var call = WasmCode()
        call.call(16_384)
        #expect(call.bytes == [WasmOpcode.call, 128, 128, 1])

        var constant = WasmCode()
        constant.i64Const(Int64.min)
        #expect(constant.bytes == [WasmOpcode.i64Const, 128, 128, 128, 128, 128, 128, 128, 128, 128, 127])
    }
}

@Suite
struct WasmPrimitiveOpsLeanTests {
    @Test
    func preservesArithmeticComparisonAndUnaryPlans() {
        let binary: [(KIRBinaryOp, LeanWasmPrimitiveOps.Plan)] = [
            (.add, .opcode(0x7c)), (.subtract, .opcode(0x7d)), (.multiply, .opcode(0x7e)),
            (.divide, .opcode(0x7f)), (.modulo, .opcode(0x81)),
            (.equal, .comparison(0x51)), (.notEqual, .comparison(0x52)),
            (.lessThan, .comparison(0x53)), (.lessOrEqual, .comparison(0x57)),
            (.greaterThan, .comparison(0x55)), (.greaterOrEqual, .comparison(0x59)),
            (.logicalAnd, .opcode(0x83)), (.logicalOr, .opcode(0x84)),
        ]
        for (operation, expected) in binary {
            #expect(LeanWasmPrimitiveOps.binary(operation) == expected)
        }
        #expect(LeanWasmPrimitiveOps.unary(.not) == .comparison(0x50))
        #expect(LeanWasmPrimitiveOps.unary(.unaryPlus) == .identity)
        #expect(LeanWasmPrimitiveOps.unary(.unaryMinus) == .negate(0x7d))
    }
}
