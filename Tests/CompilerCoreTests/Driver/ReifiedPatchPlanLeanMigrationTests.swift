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
            hasTypeArgument: hasType ? 1 : 0,
            typeNullable: typeNullable ? 1 : 0,
            markerNullable: markerNullable ? 1 : 0,
            classCheckSupported: classSupported ? 1 : 0,
            stackMapHasNull: stackMapHasNull ? 1 : 0
        )
    }

    @Test("Same checkcast opcode distinguishes normal cast and safe cast")
    func checkcastDistinction() throws {
        let cast = input(operation: 1, opcode: 0xC0)
        let safeCast = input(operation: 2, opcode: 0xC0)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(cast)) == 2)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(safeCast)) == 3)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 1, opcode: 0xC0, typeNullable: true))) == 1)
    }

    @Test("typeOf constraints and unsupported shapes are rejected")
    func rejectionCases() throws {
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01))) == 7)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01, dimensions: 1))) == 9)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 6, opcode: 0x01, stackMapHasNull: true))) == 10)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 0, opcode: 0xBD, hasType: false))) == 8)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 0, opcode: 0xBD, classSupported: false))) == 12)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 5, opcode: 0xC0))) == 11)
    }

    @Test("Instanceof nullability chooses direct opcode or helper")
    func instanceofNullability() throws {
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1))) == 4)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1, markerNullable: true))) == 5)
        #expect(try #require(LeanParser.reifiedPatchPlanAction(input(operation: 3, opcode: 0xC1, dimensions: 1, typeNullable: true))) == 4)
    }
}
