import CompilerCore
import Testing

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
