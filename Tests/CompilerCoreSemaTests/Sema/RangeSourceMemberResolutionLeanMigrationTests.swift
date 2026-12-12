import Testing
@testable import CompilerCore

@Suite("Range source member resolution Lean migration")
struct RangeSourceMemberResolutionLeanMigrationTests {
    private typealias Planner = LeanRangeSourceMemberResolutionPlanner
    private typealias PrimitiveType = LeanRangeSourceMemberResolutionPlanner.PrimitiveType

    private func resolve(
        hasClassType: Bool = false,
        nominalKind: MemberDispatchReceiverKind? = nil,
        isRangeExpr: Bool = true,
        allowSyntacticRangeExpression: Bool = false,
        isFloatingPointRangeExpr: Bool = false,
        isCharRangeExpr: Bool = false,
        isULongRangeExpr: Bool = false,
        isUIntRangeExpr: Bool = false,
        primitiveType: PrimitiveType = .none,
        isDownTo: Bool = false
    ) -> LeanRangeSourceMemberResolution {
        Planner.resolve(
            hasClassType: hasClassType,
            nominalKind: nominalKind,
            isRangeExpr: isRangeExpr,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: isFloatingPointRangeExpr,
            isCharRangeExpr: isCharRangeExpr,
            isULongRangeExpr: isULongRangeExpr,
            isUIntRangeExpr: isUIntRangeExpr,
            primitiveType: primitiveType,
            isDownTo: isDownTo
        )
    }

    @Test("Nominal class receiver kind wins over syntax and scalar type evidence")
    func nominalClassPriority() {
        let result = resolve(
            hasClassType: true,
            nominalKind: .longRange,
            isFloatingPointRangeExpr: true,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == .longRange)
        #expect(result.receiverKind == .longRange)
        #expect(result.lookupTypeKind == .longRange)
    }

    @Test("A non-range class receiver does not use the scalar syntactic fallback")
    func userDefinedRangeClassSuppression() {
        let result = resolve(
            hasClassType: true,
            nominalKind: nil,
            isCharRangeExpr: true,
            isULongRangeExpr: true,
            isUIntRangeExpr: true,
            primitiveType: .int
        )
        #expect(result.markerKind == nil)
        #expect(result.receiverKind == nil)
        #expect(result.lookupTypeKind == nil)
    }

    @Test("Syntactic range evidence is gated and floating point ranges are excluded")
    func syntacticGateAndFloatingPointExclusion() {
        #expect(resolve(isRangeExpr: false, primitiveType: .int).lookupTypeKind == nil)
        #expect(resolve(
            isRangeExpr: false,
            allowSyntacticRangeExpression: true,
            primitiveType: .int
        ).lookupTypeKind == .intRange)
        #expect(resolve(isFloatingPointRangeExpr: true, primitiveType: .int).lookupTypeKind == nil)
    }

    @Test("Unsigned range markers precede signed primitive fallback types")
    func unsignedPriority() {
        #expect(resolve(isULongRangeExpr: true, primitiveType: .int).lookupTypeKind == .ulongRange)
        #expect(resolve(isUIntRangeExpr: true, primitiveType: .long).lookupTypeKind == .uintRange)
        #expect(resolve(primitiveType: .ulong).lookupTypeKind == .ulongRange)
        #expect(resolve(primitiveType: .uint).lookupTypeKind == .uintRange)
    }

    @Test("downTo promotes range lookup types to progression types")
    func downToProgressionPromotion() {
        let intResult = resolve(primitiveType: .int, isDownTo: true)
        #expect(intResult.markerKind == .intRange)
        #expect(intResult.receiverKind == .intProgression)
        #expect(intResult.lookupTypeKind == .intProgression)

        let uintResult = resolve(isUIntRangeExpr: true, primitiveType: .uint, isDownTo: true)
        #expect(uintResult.markerKind == .uintRange)
        #expect(uintResult.receiverKind == .uintProgression)
        #expect(uintResult.lookupTypeKind == .uintProgression)
    }

    @Test("Lookup type selection rejects collection-like receiver kinds")
    func lookupTypeRejectsNonRangeKinds() {
        let result = resolve(hasClassType: true, nominalKind: .iterable)
        #expect(result.markerKind == .iterable)
        #expect(result.receiverKind == .iterable)
        #expect(result.lookupTypeKind == nil)
    }

    @Test("Generated word binding resolves through typed dispatch")
    func generatedBindingRoundTrip() {
        let input = RangeSourceMemberResolutionInput(
            hasClassType: false,
            nominalKind: 0,
            isRangeExpr: true,
            allowSyntacticRangeExpression: false,
            isFloatingPointRangeExpr: false,
            isCharRangeExpr: false,
            isULongRangeExpr: true,
            isUIntRangeExpr: false,
            primitiveType: 1,
            isDownTo: true
        )
        let result = LeanParser.runWordBatch([input])?.first
        #expect(result?.markerKind == 5)
        #expect(result?.receiverKind == 10)
        #expect(result?.lookupTypeKind == 10)
    }
}
