import Foundation

struct LeanRangeSourceMemberResolution: Equatable {
    let markerKind: MemberDispatchReceiverKind?
    let receiverKind: MemberDispatchReceiverKind?
    let lookupTypeKind: MemberDispatchReceiverKind?
}

enum LeanRangeSourceMemberResolutionPlanner {
    enum PrimitiveType: UInt8 {
        case none = 0
        case int = 1
        case long = 2
        case uint = 3
        case ulong = 4
    }

    private static let orderedReceiverKinds: [MemberDispatchReceiverKind] = [
        .intRange, .longRange, .charRange, .uintRange, .ulongRange,
        .intProgression, .longProgression, .charProgression, .uintProgression, .ulongProgression,
        .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence,
    ]

    static func resolve(
        hasClassType: Bool,
        nominalKind: MemberDispatchReceiverKind?,
        isRangeExpr: Bool,
        allowSyntacticRangeExpression: Bool,
        isFloatingPointRangeExpr: Bool,
        isCharRangeExpr: Bool,
        isULongRangeExpr: Bool,
        isUIntRangeExpr: Bool,
        primitiveType: PrimitiveType,
        isDownTo: Bool
    ) -> LeanRangeSourceMemberResolution {
        guard let result = LeanParser.runWordBatch([RangeSourceMemberResolutionInput(
            hasClassType: hasClassType,
            nominalKind: tag(for: nominalKind),
            isRangeExpr: isRangeExpr,
            allowSyntacticRangeExpression: allowSyntacticRangeExpression,
            isFloatingPointRangeExpr: isFloatingPointRangeExpr,
            isCharRangeExpr: isCharRangeExpr,
            isULongRangeExpr: isULongRangeExpr,
            isUIntRangeExpr: isUIntRangeExpr,
            primitiveType: primitiveType.rawValue,
            isDownTo: isDownTo
        )])?.first else {
            preconditionFailure("LeanRangeSourceMemberResolutionPlanner did not return a valid result")
        }
        return LeanRangeSourceMemberResolution(
            markerKind: receiverKind(forTag: result.markerKind),
            receiverKind: receiverKind(forTag: result.receiverKind),
            lookupTypeKind: receiverKind(forTag: result.lookupTypeKind)
        )
    }

    private static func tag(for kind: MemberDispatchReceiverKind?) -> UInt8 {
        guard let kind,
              let index = orderedReceiverKinds.firstIndex(of: kind),
              index < Int(UInt8.max)
        else {
            return 0
        }
        return UInt8(index + 1)
    }

    private static func receiverKind(forTag tag: UInt8) -> MemberDispatchReceiverKind? {
        guard tag > 0, Int(tag) <= orderedReceiverKinds.count else {
            return nil
        }
        return orderedReceiverKinds[Int(tag) - 1]
    }
}
