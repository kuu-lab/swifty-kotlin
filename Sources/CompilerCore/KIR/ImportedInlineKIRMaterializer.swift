enum ImportedInlineKIRMaterializer {
    static func materialize(
        importedFunctions: inout [SymbolID: KIRFunction],
        arena: KIRArena,
        types: TypeSystem,
        interner: StringInterner
    ) {
        for symbol in importedFunctions.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let function = importedFunctions[symbol] else { continue }
            importedFunctions[symbol] = materializeOne(
                function,
                arena: arena,
                types: types,
                interner: interner
            )
        }
    }

    static func materializeOne(
        _ function: KIRFunction,
        arena: KIRArena,
        types: TypeSystem,
        interner: StringInterner
    ) -> KIRFunction {
        var function = function
        let concretePrimitiveInvokeResults = LeanParser.inferConcretePrimitiveInvokeResultTypes(
            in: function,
            types: types,
            interner: interner
        )
        var symbolReferencesBySource: [KIRExprID: SymbolID] = [:]
        for instruction in function.body {
            guard case let .constValue(result, .symbolRef(symbol)) = instruction else { continue }
            symbolReferencesBySource[result] = symbol
        }
        var sourceToConsumer: [KIRExprID: KIRExprID] = [:]

        func remap(_ source: KIRExprID) -> KIRExprID {
            if let existing = sourceToConsumer[source] {
                return existing
            }
            // Imported bodies may carry exception-slot IDs that are only
            // observed by an implicit throw check and have no defining
            // instruction in the lowered body.  Keep their historical
            // unresolved-value fallback at zero while still giving every
            // ID a consumer-arena entry for type recovery and remapping.
            // Preserve symbol identity for destinations such as imported
            // global writes; codegen uses the arena expression to distinguish
            // a storage reference from a temporary value.
            let expression = symbolReferencesBySource[source].map(KIRExprKind.symbolRef) ?? .temporary(0)
            let consumer = arena.appendExpr(expression)
            sourceToConsumer[source] = consumer
            return consumer
        }

        let body = function.body.map { remapInstruction($0, using: remap) }
        let locations = function.instructionLocations.count == body.count
            ? function.instructionLocations
            : [SourceRange?](repeating: nil, count: body.count)
        function.replaceBody(body, locations: locations)
        for (source, type) in concretePrimitiveInvokeResults {
            if let consumer = sourceToConsumer[source] {
                arena.setExprType(type, for: consumer)
            }
        }
        return function
    }

    private static func remapInstruction(
        _ instruction: KIRInstruction,
        using remap: (KIRExprID) -> KIRExprID
    ) -> KIRInstruction {
        switch instruction {
        case .nop, .beginBlock, .endBlock, .label, .jump, .returnUnit,
             .beginFinallyGuard, .endFinallyGuard, .beginFinallyCleanup, .endFinallyCleanup:
            return instruction
        case let .jumpIfEqual(lhs, rhs, target):
            return .jumpIfEqual(lhs: remap(lhs), rhs: remap(rhs), target: target)
        case let .constValue(result, value):
            return .constValue(result: remap(result), value: value)
        case let .binary(op, lhs, rhs, result):
            return .binary(op: op, lhs: remap(lhs), rhs: remap(rhs), result: remap(result))
        case let .unary(op, operand, result):
            return .unary(op: op, operand: remap(operand), result: remap(result))
        case let .nullAssert(operand, result):
            return .nullAssert(operand: remap(operand), result: remap(result))
        case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
            return .call(
                symbol: symbol,
                callee: callee,
                arguments: arguments.map(remap),
                result: result.map(remap),
                canThrow: canThrow,
                thrownResult: thrownResult.map(remap),
                isSuperCall: isSuperCall,
                qualifiedSuperType: qualifiedSuperType
            )
        case let .virtualCall(symbol, callee, receiver, arguments, result, canThrow, thrownResult, dispatch):
            return .virtualCall(
                symbol: symbol,
                callee: callee,
                receiver: remap(receiver),
                arguments: arguments.map(remap),
                result: result.map(remap),
                canThrow: canThrow,
                thrownResult: thrownResult.map(remap),
                dispatch: dispatch
            )
        case let .jumpIfNotNull(value, target):
            return .jumpIfNotNull(value: remap(value), target: target)
        case let .copy(from, to):
            return .copy(from: remap(from), to: remap(to))
        case let .storeGlobal(value, symbol):
            return .storeGlobal(value: remap(value), symbol: symbol)
        case let .loadGlobal(result, symbol):
            return .loadGlobal(result: remap(result), symbol: symbol)
        case let .rethrow(value):
            return .rethrow(value: remap(value))
        case let .returnIfEqual(lhs, rhs):
            return .returnIfEqual(lhs: remap(lhs), rhs: remap(rhs))
        case let .returnValue(value):
            return .returnValue(remap(value))
        case let .nonLocalReturn(value, target):
            return .nonLocalReturn(value.map(remap), target: target)
        case let .beginNonLocalReturnScope(value, target, function):
            return .beginNonLocalReturnScope(value: remap(value), target: target, function: function)
        case .endNonLocalReturnScope:
            return instruction
        case let .resumeNonLocalReturn(value):
            return .resumeNonLocalReturn(remap(value))
        }
    }
}
