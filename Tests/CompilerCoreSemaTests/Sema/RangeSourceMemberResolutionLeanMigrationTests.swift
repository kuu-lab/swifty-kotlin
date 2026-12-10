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

    @Test("Authoritative resolution matches the pre-migration decision procedure")
    func parityWithFallback() {
        let nominalKinds: [MemberDispatchReceiverKind?] = [
            nil, .intRange, .longRange, .charRange, .uintRange, .ulongRange,
            .intProgression, .longProgression, .charProgression, .uintProgression, .ulongProgression,
        ]
        let primitiveTypes: [PrimitiveType] = [.none, .int, .long, .uint, .ulong]
        for index in 0..<256 {
            let hasClassType = index & 1 != 0
            let nominalKind = nominalKinds[(index / 2) % nominalKinds.count]
            let isRangeExpr = index & 2 != 0
            let allowSyntactic = index & 4 != 0
            let isFloating = index & 8 != 0
            let isChar = index & 16 != 0
            let isULong = index & 32 != 0
            let isUInt = index & 64 != 0
            let primitiveType = primitiveTypes[(index / 3) % primitiveTypes.count]
            let isDownTo = index & 128 != 0
            let input = (
                hasClassType, nominalKind, isRangeExpr, allowSyntactic, isFloating,
                isChar, isULong, isUInt, primitiveType, isDownTo
            )
            let lean = resolve(
                hasClassType: input.0,
                nominalKind: input.1,
                isRangeExpr: input.2,
                allowSyntacticRangeExpression: input.3,
                isFloatingPointRangeExpr: input.4,
                isCharRangeExpr: input.5,
                isULongRangeExpr: input.6,
                isUIntRangeExpr: input.7,
                primitiveType: input.8,
                isDownTo: input.9
            )
            #expect(lean == fallback(input), "input \(index): \(input)")
        }
    }

    private func fallback(
        _ input: (
            Bool, MemberDispatchReceiverKind?, Bool, Bool, Bool,
            Bool, Bool, Bool, PrimitiveType, Bool
        )
    ) -> LeanRangeSourceMemberResolution {
        let (hasClassType, nominalKind, isRangeExpr, allowSyntactic, isFloating, isChar, isULong, isUInt, primitiveType, isDownTo) = input
        let marker: MemberDispatchReceiverKind?
        if hasClassType {
            marker = nominalKind
        } else if isRangeExpr || allowSyntactic {
            if isFloating {
                marker = nil
            } else if isChar {
                marker = .charRange
            } else if isULong || primitiveType == .ulong {
                marker = .ulongRange
            } else if isUInt || primitiveType == .uint {
                marker = .uintRange
            } else if primitiveType == .long {
                marker = .longRange
            } else if primitiveType == .int {
                marker = .intRange
            } else {
                marker = nil
            }
        } else {
            marker = nil
        }

        let receiver: MemberDispatchReceiverKind?
        if isDownTo {
            switch marker {
            case .intRange: receiver = .intProgression
            case .longRange: receiver = .longProgression
            case .charRange: receiver = .charProgression
            case .uintRange: receiver = .uintProgression
            case .ulongRange: receiver = .ulongProgression
            default: receiver = marker
            }
        } else {
            receiver = marker
        }

        let lookup: MemberDispatchReceiverKind?
        switch receiver {
        case .intRange, .longRange, .charRange, .uintRange, .ulongRange,
             .intProgression, .longProgression, .charProgression, .uintProgression, .ulongProgression:
            lookup = receiver
        default:
            lookup = nil
        }
        return LeanRangeSourceMemberResolution(markerKind: marker, receiverKind: receiver, lookupTypeKind: lookup)
    }
}
