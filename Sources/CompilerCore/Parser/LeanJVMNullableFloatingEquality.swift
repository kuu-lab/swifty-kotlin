package enum LeanJVMNullableFloatingEquality {
    package enum Plan: Equatable {
        case fallback
        case nullableIEEE(primitive: JVMValueType, inverted: Bool)
    }

    private static func shapeTag(_ type: JVMValueType) -> UInt8 {
        if type == .float { return 0 }
        if type == .double { return 1 }
        switch type.referenceName {
        case "java/lang/Float": return 2
        case "java/lang/Double": return 3
        case nil: return 4
        default: return 5
        }
    }

    package static func plan(op: BinaryOp, left: JVMValueType, right: JVMValueType) -> Plan? {
        guard let result = LeanParser.jvmNullableFloatingEquality(
            operatorCode: op.leanCode,
            leftShape: shapeTag(left),
            rightShape: shapeTag(right)
        ), result.inverted <= 1 else { return nil }

        if result.route == 0, result.floatingTag == UInt8.max, result.inverted == 0 {
            return .fallback
        }
        guard result.route == 1 else { return nil }
        let primitive: JVMValueType
        switch result.floatingTag {
        case 0: primitive = .float
        case 1: primitive = .double
        default: return nil
        }
        return .nullableIEEE(primitive: primitive, inverted: result.inverted == 1)
    }
}
