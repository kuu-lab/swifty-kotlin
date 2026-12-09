extension LeanParser {
    enum FunctionValueSamQuery: Equatable {
        case samFunction(TypeID)
        case withParameterNullability(function: TypeID, parameter: TypeID)
        case expressionType
        case isFunction(TypeID)
        case hasWitness(source: TypeID, target: TypeID)
        case namedCallCandidateCount
        case candidateReturnsFunction(Int)
        case wasSamConverted
        case isClass(TypeID)
        case isLambda
        case underlyingFunction
        case mappedParameter
        case isClassWhenNonNullable(TypeID)
        case isSubtype(source: TypeID, target: TypeID)

        fileprivate init(code: UInt8, first: UInt64, second: UInt64) {
            switch code {
            case 0: self = .samFunction(decodeSamType(first))
            case 1: self = .withParameterNullability(function: decodeSamType(first), parameter: decodeSamType(second))
            case 2: self = .expressionType
            case 3: self = .isFunction(decodeSamType(first))
            case 4: self = .hasWitness(source: decodeSamType(first), target: decodeSamType(second))
            case 5: self = .namedCallCandidateCount
            case 6: self = .candidateReturnsFunction(Int(first))
            case 7: self = .wasSamConverted
            case 8: self = .isClass(decodeSamType(first))
            case 9: self = .isLambda
            case 10: self = .underlyingFunction
            case 11: self = .mappedParameter
            case 12: self = .isClassWhenNonNullable(decodeSamType(first))
            case 13: self = .isSubtype(source: decodeSamType(first), target: decodeSamType(second))
            default: preconditionFailure("Invalid Lean function-value SAM query")
            }
        }
    }

    enum FunctionValueSamAnswer {
        case type(TypeID?)
        case flag(Bool)
        case count(Int)

        fileprivate var word: UInt64 {
            switch self {
            case let .type(type): type.map(encodeSamType) ?? 0
            case let .flag(flag): flag ? 1 : 0
            case let .count(count): UInt64(count)
            }
        }
    }

    struct FunctionValueSamBinding: Equatable {
        let function: TypeID
        let interface: TypeID
        let rebindExpression: Bool
    }

    typealias FunctionValueSamFacts = (FunctionValueSamQuery) -> FunctionValueSamAnswer

    private typealias SamQueryCallback = @convention(c) (UnsafeRawPointer, UInt8, UInt64, UInt64) -> UInt64
    private typealias SamPlan = @convention(c) (
        UInt8, UInt64, UnsafeRawPointer, SamQueryCallback, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt64

    private static let functionValueSamPlan = featureSymbol(
        "kswiftk_lean_parser_function_value_sam_plan_v1",
        as: SamPlan.self
    )

    static func functionValueSamExpectedType(_ parameter: TypeID, query: FunctionValueSamFacts) -> TypeID {
        let result = runFunctionValueSamPlan(operation: 0, input: encodeSamType(parameter), query: query)
        return decodeSamType(result.tag)
    }

    static func resolvedFunctionValueSamBinding(isSpread: Bool, query: FunctionValueSamFacts) -> FunctionValueSamBinding? {
        let result = runFunctionValueSamPlan(operation: 1, input: isSpread ? 1 : 0, query: query)
        switch result.tag {
        case 0:
            return nil
        case 1, 2:
            return FunctionValueSamBinding(
                function: decodeSamType(result.function),
                interface: decodeSamType(result.interface),
                rebindExpression: result.tag == 2
            )
        default:
            preconditionFailure("Invalid Lean function-value SAM binding")
        }
    }

    private static func runFunctionValueSamPlan(
        operation: UInt8,
        input: UInt64,
        query: FunctionValueSamFacts
    ) -> (tag: UInt64, function: UInt64, interface: UInt64) {
        let plan = requireLeanResult(functionValueSamPlan)
        var function: UInt64 = 0
        var interface: UInt64 = 0
        let tag = withoutActuallyEscaping(query) { scopedQuery in
            withUnsafePointer(to: scopedQuery) { pointer in
                plan(operation, input, pointer, { context, code, first, second in
                    let facts = context.assumingMemoryBound(to: FunctionValueSamFacts.self).pointee
                    return facts(FunctionValueSamQuery(code: code, first: first, second: second)).word
                }, &function, &interface)
            }
        }
        precondition(tag != UInt64.max, "Lean function-value SAM planning failed")
        return (tag, function, interface)
    }

    private static func encodeSamType(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue)) + 1
    }

    private static func decodeSamType(_ word: UInt64) -> TypeID {
        precondition(word > 0 && word <= UInt64(UInt32.max) + 1, "Invalid Lean function-value SAM type")
        return TypeID(rawValue: Int32(bitPattern: UInt32(word - 1)))
    }
}
