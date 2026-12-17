import CompilerCore
import Testing

@Suite
struct JVMBinaryEmissionLeanTests {
    @Test
    func preservesSignedUnsignedAndWideOpcodeSelection() {
        #expect(LeanJVMBinaryEmission.plan(.divide, left: .uint) == .unsignedDivision(remainder: false))
        #expect(LeanJVMBinaryEmission.plan(.modulo, left: .ulong) == .unsignedDivision(remainder: true))
        #expect(LeanJVMBinaryEmission.plan(.shr, left: .long) == .opcode(0x7b))
        #expect(LeanJVMBinaryEmission.plan(.shr, left: .ulong) == .opcode(0x7d))
        #expect(LeanJVMBinaryEmission.plan(.ushr, left: .int) == .opcode(0x7c))
        #expect(LeanJVMBinaryEmission.plan(.divide, left: .double) == .opcode(0x6f))
    }

    @Test
    func preservesNaNComparePolarityAndReferenceEquality() {
        #expect(LeanJVMBinaryEmission.plan(.lessThan, left: .float) ==
                .numericComparison(branch: 0x9b, prelude: 0x96, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.greaterThan, left: .double) ==
                .numericComparison(branch: 0x9d, prelude: 0x97, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.equal, left: .boolean) ==
                .numericComparison(branch: 0x9f, prelude: nil, unsigned: false))
        #expect(LeanJVMBinaryEmission.plan(.lessThan, left: .uint) ==
                .numericComparison(branch: 0x9b, prelude: nil, unsigned: true))
        #expect(LeanJVMBinaryEmission.plan(.notEqual, left: .string) == .referenceEquality(negated: true))
        #expect(LeanJVMBinaryEmission.plan(.elvis, left: .int) == .unsupported)
    }
}
