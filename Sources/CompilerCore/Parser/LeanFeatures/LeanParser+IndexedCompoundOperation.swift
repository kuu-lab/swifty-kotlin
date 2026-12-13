enum IndexedCompoundOperation {
    enum Callee: UInt8 {
        case add = 1, subtract, multiply, divide, remainder
        case floatAdd, floatSubtract, floatMultiply, floatDivide, floatRemainder
        case doubleAdd, doubleSubtract, doubleMultiply, doubleDivide, doubleRemainder
        case unsignedDivide, unsignedRemainder, concat

        var runtimeName: String {
            switch self {
            case .add: "kk_op_add"
            case .subtract: "kk_op_sub"
            case .multiply: "kk_op_mul"
            case .divide: "kk_op_div"
            case .remainder: "kk_op_mod"
            case .floatAdd: "kk_op_fadd"
            case .floatSubtract: "kk_op_fsub"
            case .floatMultiply: "kk_op_fmul"
            case .floatDivide: "kk_op_fdiv"
            case .floatRemainder: "kk_op_fmod"
            case .doubleAdd: "kk_op_dadd"
            case .doubleSubtract: "kk_op_dsub"
            case .doubleMultiply: "kk_op_dmul"
            case .doubleDivide: "kk_op_ddiv"
            case .doubleRemainder: "kk_op_dmod"
            case .unsignedDivide: "kk_op_udiv"
            case .unsignedRemainder: "kk_op_urem"
            case .concat: "__kk_string_concat_flat"
            }
        }
    }

    enum Conversion: UInt8 {
        case identity = 0, stringify, floatToDouble, intToFloat, intToDouble
        case longToFloat, longToDouble, toByte, toShort, toUByte, toUShort
    }

    struct Plan {
        let callee: Callee
        let elementConversion: Conversion
        let valueConversion: Conversion
        let resultConversion: Conversion
    }
}

extension LeanParser {
    private enum IndexedOperandKind: UInt8 {
        case other = 0, string, nullableString, float, double, int, long, uint, ulong
        case byte, short, ubyte, ushort

        init(_ kind: TypeKind) {
            switch kind {
            case .stringStruct(.nonNull): self = .string
            case .stringStruct(.nullable): self = .nullableString
            case .primitive(.float, _): self = .float
            case .primitive(.double, _): self = .double
            case .primitive(.int, _): self = .int
            case .primitive(.long, _): self = .long
            case .primitive(.uint, _): self = .uint
            case .primitive(.ulong, _): self = .ulong
            case .primitive(.byte, _): self = .byte
            case .primitive(.short, _): self = .short
            case .primitive(.ubyte, _): self = .ubyte
            case .primitive(.ushort, _): self = .ushort
            default: self = .other
            }
        }
    }

    private static let indexedCompoundOperationBinding = IndexedCompoundOperationScalar(
        resolve: resolveFeatureSymbol
    )

    static func indexedCompoundOperation(
        _ op: CompoundAssignOp,
        elementType: TypeID?,
        valueType: TypeID,
        resultType: TypeID,
        sema: SemaModule
    ) -> IndexedCompoundOperation.Plan? {
        let operation: UInt8 = switch op {
        case .plusAssign: 1
        case .minusAssign: 2
        case .timesAssign: 3
        case .divAssign: 4
        case .modAssign: 5
        }
        let types = sema.types
        let element = elementType.map { IndexedOperandKind(types.kind(of: $0)) } ?? .other
        let rawValueKind = IndexedOperandKind(types.kind(of: valueType))
        let valueKind: IndexedOperandKind
        if rawValueKind == .other {
            switch types.kind(of: types.makeNonNullable(valueType)) {
            case .primitive(.int, _): valueKind = .int
            case .primitive(.long, _): valueKind = .long
            case .primitive(.byte, _): valueKind = .byte
            case .primitive(.short, _): valueKind = .short
            default: valueKind = .other
            }
        } else {
            valueKind = rawValueKind
        }
        let resultKind = types.kind(of: resultType)
        let row = IndexedCompoundOperationInput(
            operation: operation, elementKind: element.rawValue, valueKind: valueKind.rawValue,
            resultKind: IndexedOperandKind(resultKind).rawValue,
            wrapResult: types.nullability(of: resultType) == .nonNull ? 1 : 0
        )
        guard let result = indexedCompoundOperationBinding?.call(row),
              let callee = IndexedCompoundOperation.Callee(rawValue: result.callee),
              let elementConversion = IndexedCompoundOperation.Conversion(rawValue: result.elementConversion),
              let valueConversion = IndexedCompoundOperation.Conversion(rawValue: result.valueConversion),
              let resultConversion = IndexedCompoundOperation.Conversion(rawValue: result.resultConversion)
        else {
            reportUnavailable(sema.diagnostics, at: nil)
            return nil
        }
        return .init(
            callee: callee, elementConversion: elementConversion,
            valueConversion: valueConversion, resultConversion: resultConversion
        )
    }
}
