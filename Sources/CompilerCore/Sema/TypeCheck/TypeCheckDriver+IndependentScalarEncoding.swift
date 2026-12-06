extension TypeCheckDriver {
    // Word layout contract for ParserProofs.Runtime.IndependentScalarExpressions:
    // version, function mask, signature mask, body kind, parameter counts,
    // parameter names, scalar-parameter flags, vararg flags, default-value flags,
    // then fixed-width expression records (form, id, name, operator, local flags,
    // return flags). The Lean module owns all eligibility decisions.
    func encodeIndependentScalarExpressions(_ function: FunDecl, symbol: SymbolID) -> [UInt64]? {
        func word(_ value: Int32) -> UInt64? {
            guard value >= 0 else { return nil }
            return UInt64(value)
        }
        func boolWord(_ value: Bool) -> UInt64 { value ? 1 : 0 }
        func appendTable(_ values: [UInt64], to words: inout [UInt64]) {
            words.append(UInt64(values.count))
            words.append(contentsOf: values)
        }

        var functionMask: UInt64 = 0
        if function.returnType != nil { functionMask |= 1 }
        if function.receiverType != nil { functionMask |= 2 }
        if function.contextReceivers.isEmpty { functionMask |= 4 }
        if function.typeParams.isEmpty { functionMask |= 8 }
        if function.isInline { functionMask |= 16 }
        if function.isSuspend { functionMask |= 32 }
        if function.annotations.isEmpty { functionMask |= 64 }

        let signature = sema.symbols.functionSignature(for: symbol)
        var signatureMask: UInt64 = 0
        if let signature {
            signatureMask |= 1
            if signature.typeParameterSymbols.isEmpty { signatureMask |= 2 }
            if signature.contextReceiverTypes.isEmpty { signatureMask |= 4 }
            if signature.receiverType == nil { signatureMask |= 8 }
            if isIndependentScalarType(signature.returnType) { signatureMask |= 16 }
        }

        let bodyKind: UInt64
        var pending: [ExprID]
        switch function.body {
        case let .expr(root, _):
            bodyKind = 1
            pending = [root]
        case let .block(statements, _):
            bodyKind = 2
            pending = statements
        case .unit:
            bodyKind = 0
            pending = []
        }

        var words: [UInt64] = [
            1,
            functionMask,
            signatureMask,
            bodyKind,
            UInt64(signature?.valueParameterSymbols.count ?? 0),
            UInt64(function.valueParams.count),
        ]
        var parameterNames: [UInt64] = []
        parameterNames.reserveCapacity(function.valueParams.count)
        for parameter in function.valueParams {
            guard let name = word(parameter.name.rawValue) else { return nil }
            parameterNames.append(name)
        }
        appendTable(parameterNames, to: &words)
        appendTable(signature?.parameterTypes.map { boolWord(isIndependentScalarType($0)) } ?? [], to: &words)
        appendTable(signature?.valueParameterIsVararg.map(boolWord) ?? [], to: &words)
        appendTable(signature?.valueParameterHasDefaultValues.map(boolWord) ?? [], to: &words)

        let nodeCountIndex = words.count
        words.append(0)
        var nodeCount = 0
        var visited: Set<ExprID> = []
        while let expression = pending.popLast() {
            guard visited.insert(expression).inserted else { continue }
            guard let node = ast.arena.expr(expression), let id = word(expression.rawValue) else { return nil }
            var form: UInt64 = 17
            var name: UInt64 = 0
            var binaryOp: UInt64 = 0
            var localFlags: UInt64 = 0
            var returnFlags: UInt64 = 0
            switch node {
            case .intLiteral: form = 0
            case .longLiteral: form = 1
            case .uintLiteral: form = 2
            case .ulongLiteral: form = 3
            case .floatLiteral: form = 4
            case .doubleLiteral: form = 5
            case .charLiteral: form = 6
            case .boolLiteral: form = 7
            case .stringLiteral: form = 8
            case let .nameRef(referenced, _):
                form = 9
                guard let encodedName = word(referenced.rawValue) else { return nil }
                name = encodedName
            case let .localDecl(localName, _, _, initializer, delegated, lateinit, _):
                form = 10
                guard let encodedName = word(localName.rawValue) else { return nil }
                name = encodedName
                if delegated { localFlags |= 1 }
                if lateinit { localFlags |= 2 }
                if let initializer {
                    localFlags |= 4
                    pending.append(initializer)
                }
            case let .localAssign(localName, value, _):
                form = 11
                guard let encodedName = word(localName.rawValue) else { return nil }
                name = encodedName
                pending.append(value)
            case let .returnExpr(value, label, _):
                form = 12
                if label != nil { returnFlags |= 1 }
                if let value {
                    returnFlags |= 2
                    pending.append(value)
                }
            case let .blockExpr(statements, trailing, _):
                form = 13
                pending += statements
                if let trailing { pending.append(trailing) }
            case let .unaryExpr(_, operand, _):
                form = 14
                pending.append(operand)
            case let .binary(op, lhs, rhs, _):
                form = 15
                binaryOp = switch op {
                case .add: 0
                case .subtract: 1
                case .multiply: 2
                case .divide: 3
                case .modulo: 4
                case .equal: 5
                case .notEqual: 6
                case .identityEqual: 7
                case .notIdentityEqual: 8
                case .lessThan: 9
                case .lessOrEqual: 10
                case .greaterThan: 11
                case .greaterOrEqual: 12
                case .logicalAnd: 13
                case .logicalOr: 14
                case .elvis: 15
                case .rangeTo: 16
                case .rangeUntil: 17
                case .downTo: 18
                case .step: 19
                case .bitwiseAnd: 20
                case .bitwiseOr: 21
                case .bitwiseXor: 22
                case .shl: 23
                case .shr: 24
                case .ushr: 25
                }
                pending += [lhs, rhs]
            case let .ifExpr(condition, thenExpr, elseExpr, _):
                form = 16
                pending += [condition, thenExpr]
                if let elseExpr { pending.append(elseExpr) }
            default:
                break
            }
            words.append(contentsOf: [form, id, name, binaryOp, localFlags, returnFlags])
            nodeCount += 1
        }
        words[nodeCountIndex] = UInt64(nodeCount)
        return words
    }
}
