extension LeanParser {
    private enum InlineInvokeOperation: UInt64 {
        case constant, copy, redefine, call, virtualCall
    }

    private static let inlinePrimitiveInvokeResultsEntry = featureSymbol(
        "kswiftk_lean_parser_inline_primitive_invoke_results", as: WordPlan.self
    )

    private static let callbackInvokeNames: Set<String> = Set([
        "kk_function_invoke",
        "kk_function_invoke_0",
        "kk_function_invoke_2",
        "kk_function_invoke_3",
        "kk_function_invoke_4",
        "kk_function_invoke_5",
        "kk_function_invoke_6",
        "kk_suspend_function_invoke",
        "kk_suspend_function_invoke_0",
        "kk_suspend_function_invoke_2",
        "kk_suspend_function_invoke_3",
        "kk_suspend_function_invoke_4",
        "kk_suspend_function_invoke_5",
        "kk_suspend_function_invoke_6",
    ] + (7...22).map { "kk_function_invoke_\($0)" })

    static func inferConcretePrimitiveInvokeResultTypes(
        in function: KIRFunction,
        types: TypeSystem,
        interner: StringInterner
    ) -> [KIRExprID: TypeID] {
        let parameterReturns = Dictionary(uniqueKeysWithValues: function.params.compactMap { parameter -> (SymbolID, TypeID)? in
            guard case let .functionType(callbackType) = types.kind(of: parameter.type),
                  case .primitive(_, .nonNull) = types.kind(of: callbackType.returnType)
            else { return nil }
            return (parameter.symbol, callbackType.returnType)
        })
        guard !parameterReturns.isEmpty else { return [:] }

        func word(_ rawValue: Int32?) -> UInt64 {
            rawValue.map { UInt64(UInt32(bitPattern: $0)) } ?? UInt64.max
        }

        var input: [UInt64] = []
        var callCount = 0

        func append(
            _ operation: InlineInvokeOperation,
            _ result: KIRExprID?,
            _ operand: KIRExprID? = nil,
            _ thrown: KIRExprID? = nil,
            parameterReturn: TypeID? = nil
        ) {
            input.append(operation.rawValue)
            input.append(word(result?.rawValue))
            input.append(word(operand?.rawValue))
            input.append(word(thrown?.rawValue))
            input.append(word(parameterReturn?.rawValue))
        }

        for instruction in function.body {
            switch instruction {
            case let .constValue(result, .symbolRef(symbol)):
                append(.constant, result, parameterReturn: parameterReturns[symbol])
            case let .constValue(result, _), let .binary(_, _, _, result), let .unary(_, _, result),
                 let .nullAssert(_, result), let .loadGlobal(result, _):
                append(.redefine, result)
            case let .copy(from, to):
                append(.copy, to, from)
            case let .call(symbol, callee, arguments, result, _, thrown, _, _):
                let callback = callbackInvokeNames.contains(interner.resolve(callee)) ? arguments.first : nil
                append(.call, result, callback, thrown, parameterReturn: symbol.flatMap { parameterReturns[$0] })
                if result != nil { callCount += 1 }
            case let .virtualCall(_, _, _, _, result, _, thrown, _):
                append(.virtualCall, result, nil, thrown)
            default:
                break
            }
        }

        guard callCount > 0 else { return [:] }
        guard let entry = inlinePrimitiveInvokeResultsEntry else {
            preconditionFailure("Lean imported inline invoke result inference is unavailable")
        }
        var output = [UInt64](repeating: 0, count: callCount * 2)
        let count = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                entry(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        guard count <= UInt64(output.count), count.isMultiple(of: 2) else {
            preconditionFailure("Lean imported inline invoke result inference returned an invalid plan")
        }
        var result: [KIRExprID: TypeID] = [:]
        for index in stride(from: 0, to: Int(count), by: 2) {
            let expression = KIRExprID(rawValue: Int32(bitPattern: UInt32(output[index])))
            let type = TypeID(rawValue: Int32(bitPattern: UInt32(output[index + 1])))
            result[expression] = type
        }
        return result
    }
}
