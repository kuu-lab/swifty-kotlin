import Testing
@testable import CompilerCore

@Suite("Reified patch plan Lean migration")
struct ReifiedPatchPlanLeanMigrationTests {
    private func input(
        operation: UInt8,
        opcode: UInt8,
        dimensions: UInt8 = 0,
        hasType: Bool = true,
        typeNullable: Bool = false,
        markerNullable: Bool = false,
        classSupported: Bool = true,
        stackMapHasNull: Bool = false
    ) -> ReifiedPatchPlanInput {
        ReifiedPatchPlanInput(
            operation: operation,
            placeholderOpcode: opcode,
            dimensions: dimensions,
            hasTypeArgument: hasType,
            typeNullable: typeNullable,
            markerNullable: markerNullable,
            classCheckSupported: classSupported,
            stackMapHasNull: stackMapHasNull
        )
    }

    @Test("typeOf constraints and unsupported shapes are rejected")
    func rejectionCases() throws {
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01))) == .typeOfHelper)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01, dimensions: 1))) == .rejectTypeOfArray)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01, stackMapHasNull: true))) == .rejectTypeOfNullStackMap)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 0, opcode: 0xBD, hasType: false))) == .rejectMissingTypeArgument)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 0, opcode: 0xBD, classSupported: false))) == .rejectUnsupportedClassType)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 5, opcode: 0xC0))) == .rejectUnsupportedForm)
    }

    @Test("Instanceof nullability chooses direct opcode or helper")
    func instanceofNullability() throws {
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1))) == .instanceOf)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1, markerNullable: true))) == .isOrNullHelper)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1, dimensions: 1, typeNullable: true))) == .instanceOf)
    }
}
