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

    typealias Conversion = LeanBindings.IndexedCompoundOperation.Conversion

    struct Plan {
        let callee: Callee
        let elementConversion: Conversion
        let valueConversion: Conversion
        let resultConversion: Conversion
    }
}

extension LeanParser {
    private typealias IndexedOperandKind = LeanBindings.IndexedCompoundOperation.OperandKind

    private static func indexedOperandKind(_ kind: TypeKind) -> IndexedOperandKind {
        switch kind {
        case .stringStruct(.nonNull): .string
        case .stringStruct(.nullable): .nullableString
        case .primitive(.float, _): .float
        case .primitive(.double, _): .double
        case .primitive(.int, _): .int
        case .primitive(.long, _): .long
        case .primitive(.uint, _): .uint
        case .primitive(.ulong, _): .ulong
        case .primitive(.byte, _): .byte
        case .primitive(.short, _): .short
        case .primitive(.ubyte, _): .ubyte
        case .primitive(.ushort, _): .ushort
        default: .other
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
        let element = elementType.map { indexedOperandKind(types.kind(of: $0)) } ?? .other
        let rawValueKind = indexedOperandKind(types.kind(of: valueType))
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
            operation: operation,
            elementKind: element,
            valueKind: valueKind,
            resultKind: indexedOperandKind(resultKind),
            wrapResult: types.nullability(of: resultType) == .nonNull
        )
        guard let result = indexedCompoundOperationBinding?.call(row),
              let callee = IndexedCompoundOperation.Callee(rawValue: result.callee)
        else {
            reportUnavailable(sema.diagnostics, at: nil)
            return nil
        }
        return .init(
            callee: callee,
            elementConversion: result.elementConversion,
            valueConversion: result.valueConversion,
            resultConversion: result.resultConversion
        )
    }
}
