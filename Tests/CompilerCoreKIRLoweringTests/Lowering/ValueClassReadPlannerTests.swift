import Testing

@testable import CompilerCore

@Suite
struct ValueClassReadPlannerTests {
    private static func inputFromFlags(_ flags: UInt64) -> LeanValueClassReadPlanner.Input {
        .init(
            executingConstructorThis: flags & 1 != 0,
            valueClassReceiver: flags & 2 != 0,
            nullableUnderlyingReceiver: flags & 4 != 0,
            nullableUnderlyingRepresentation: flags & 8 != 0,
            primitivePayloadUnbox: flags & 16 != 0,
            nullableReferenceBackedReceiver: flags & 32 != 0,
            nonNullValueClassReceiver: flags & 64 != 0,
            receiverAlreadyRawPayload: flags & 128 != 0
        )
    }

    @Test
    func leanPlanMatchesLegacyFallbackForEveryInputCombination() throws {
        for flags in UInt64(0)..<UInt64(256) {
            let input = Self.inputFromFlags(flags)
            let leanPlan = try #require(LeanValueClassReadPlanner.plan(input))
            let fallback = LeanValueClassReadPlanner.fallbackPlan(input)
            #expect(leanPlan.action == fallback.action)
            #expect(leanPlan.usesZeroClassID == fallback.usesZeroClassID)
            #expect(leanPlan.marksRawPayload == fallback.marksRawPayload)
        }
    }

    @Test
    func actionPriorityIsPreserved() throws {
        func plan(
            executing: Bool = false,
            valueClass: Bool = true,
            nullableReceiver: Bool = false,
            nullableRepr: Bool = false,
            primitive: Bool = false,
            refBacked: Bool = false,
            nonNull: Bool = false,
            rawPayload: Bool = false
        ) throws -> LeanValueClassReadPlanner.Plan {
            try #require(LeanValueClassReadPlanner.plan(.init(
                executingConstructorThis: executing,
                valueClassReceiver: valueClass,
                nullableUnderlyingReceiver: nullableReceiver,
                nullableUnderlyingRepresentation: nullableRepr,
                primitivePayloadUnbox: primitive,
                nullableReferenceBackedReceiver: refBacked,
                nonNullValueClassReceiver: nonNull,
                receiverAlreadyRawPayload: rawPayload
            )))
        }
        #expect(try plan(executing: true).action == .keepRuntimeRead)
        #expect(try plan(valueClass: false).action == .keepRuntimeRead)
        #expect(try plan(nullableReceiver: true).action == .keepRuntimeRead)
        #expect(try plan(nullableRepr: true, primitive: true).action == .copyNullableUnderlyingRawPayload)
        #expect(try plan(primitive: true, refBacked: true).action == .normalizePrimitivePayload)
        #expect(try plan(refBacked: true).action == .unboxNullableReferenceBox)
        #expect(try plan().action == .copyPayload)
    }

    @Test
    func zeroClassIDOnlyForRawPrimitivePayload() throws {
        let rawPrimitive = try #require(LeanValueClassReadPlanner.plan(.init(
            executingConstructorThis: false,
            valueClassReceiver: true,
            nullableUnderlyingReceiver: false,
            nullableUnderlyingRepresentation: false,
            primitivePayloadUnbox: true,
            nullableReferenceBackedReceiver: false,
            nonNullValueClassReceiver: false,
            receiverAlreadyRawPayload: true
        )))
        #expect(rawPrimitive.usesZeroClassID)

        let boxedPrimitive = try #require(LeanValueClassReadPlanner.plan(.init(
            executingConstructorThis: false,
            valueClassReceiver: true,
            nullableUnderlyingReceiver: false,
            nullableUnderlyingRepresentation: false,
            primitivePayloadUnbox: true,
            nullableReferenceBackedReceiver: false,
            nonNullValueClassReceiver: false,
            receiverAlreadyRawPayload: false
        )))
        #expect(!boxedPrimitive.usesZeroClassID)
    }

    @Test
    func copyPayloadMarksRawOnlyForNonNullValueClassReceiver() throws {
        func input(nonNull: Bool) -> LeanValueClassReadPlanner.Input {
            .init(
                executingConstructorThis: false,
                valueClassReceiver: true,
                nullableUnderlyingReceiver: false,
                nullableUnderlyingRepresentation: false,
                primitivePayloadUnbox: false,
                nullableReferenceBackedReceiver: false,
                nonNullValueClassReceiver: nonNull,
                receiverAlreadyRawPayload: false
            )
        }
        let nonNullPlan = try #require(LeanValueClassReadPlanner.plan(input(nonNull: true)))
        #expect(nonNullPlan.marksRawPayload)
        let otherPlan = try #require(LeanValueClassReadPlanner.plan(input(nonNull: false)))
        #expect(!otherPlan.marksRawPayload)
    }
    @Test("Missing generated binding disables only this feature")
    func missingSymbolResolution() {
        var resolutions = 0
        let scalar = ValueClassReadPlanScalar { _ in
            resolutions += 1
            return nil
        }
        #expect(scalar == nil)
        #expect(resolutions == 1)
        #expect(ValueClassReadPlanScalar(resolve: LeanParser.resolveFeatureSymbol) != nil)
    }

    @Test("Generated scalar binding resolves directly")
    func directGeneratedBinding() {
        let scalar = ValueClassReadPlanScalar(resolve: LeanParser.resolveFeatureSymbol)
        #expect(scalar != nil)
        #expect(scalar?.call(ValueClassReadPlanInput(executingConstructorThis: 1, valueClassReceiver: 0, nullableUnderlyingReceiver: 0, nullableUnderlyingRepresentation: 0, primitivePayloadUnbox: 0, nullableReferenceBackedReceiver: 0, nonNullValueClassReceiver: 0, receiverAlreadyRawPayload: 0))?.action == 0)
    }

}
