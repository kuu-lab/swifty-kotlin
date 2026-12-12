private struct SerializedIndependentScalarNode {
    let expression: ExprID
    let encodedID: UInt64
    let form: UInt64
    let name: UInt64
    let binaryOp: UInt64
    let localFlags: UInt64
    let returnFlags: UInt64
    let children: [ExprID]
}

extension TypeCheckDriver {
    // Word layout contract for ParserProofs.Runtime.IndependentScalarExpressions:
    // version, function mask, signature mask, body kind, parameter counts,
    // parameter names, scalar-parameter flags, vararg flags, default-value flags,
    // root node indexes, then variable-width expression records (form, id, name,
    // operator, local flags, return flags, child count, child indexes). Swift owns
    // serialization only; Lean owns traversal, eligibility, selection, and the
    // local-reference closure.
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
        let rootExpressions: [ExprID]
        switch function.body {
        case let .expr(root, _):
            bodyKind = 1
            rootExpressions = [root]
        case let .block(statements, _):
            bodyKind = 2
            rootExpressions = statements
        case .unit:
            bodyKind = 0
            rootExpressions = []
        }

        var words: [UInt64] = [
            2,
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

        // Enumerate the object graph only so that it can be serialized. These
        // visited markers are not selection state: the emitted child edges are
        // the authoritative graph, and Lean recomputes the reached ExprIDs.
        var pending = rootExpressions
        var serializedIDs: Set<ExprID> = []
        var nodes: [SerializedIndependentScalarNode] = []
        while let expression = pending.popLast() {
            guard serializedIDs.insert(expression).inserted else { continue }
            guard let node = ast.arena.expr(expression), let id = word(expression.rawValue) else { return nil }
            var form: UInt64 = 17
            var name: UInt64 = 0
            var binaryOp: UInt64 = 0
            var localFlags: UInt64 = 0
            var returnFlags: UInt64 = 0
            var children: [ExprID] = []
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
                    children = [initializer]
                    pending.append(initializer)
                }
            case let .localAssign(localName, value, _):
                form = 11
                guard let encodedName = word(localName.rawValue) else { return nil }
                name = encodedName
                children = [value]
                pending.append(value)
            case let .returnExpr(value, label, _):
                form = 12
                if label != nil { returnFlags |= 1 }
                if let value {
                    returnFlags |= 2
                    children = [value]
                    pending.append(value)
                }
            case let .blockExpr(statements, trailing, _):
                form = 13
                children = statements + (trailing.map { [$0] } ?? [])
                pending += children
            case let .unaryExpr(_, operand, _):
                form = 14
                children = [operand]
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
                children = [lhs, rhs]
                pending += children
            case let .ifExpr(condition, thenExpr, elseExpr, _):
                form = 16
                children = [condition, thenExpr] + (elseExpr.map { [$0] } ?? [])
                pending += children
            default:
                break
            }
            nodes.append(SerializedIndependentScalarNode(
                expression: expression,
                encodedID: id,
                form: form,
                name: name,
                binaryOp: binaryOp,
                localFlags: localFlags,
                returnFlags: returnFlags,
                children: children
            ))
        }

        var nodeIndexes: [ExprID: Int] = [:]
        nodeIndexes.reserveCapacity(nodes.count)
        for (index, node) in nodes.enumerated() {
            nodeIndexes[node.expression] = index
        }

        var encodedRoots: [UInt64] = []
        encodedRoots.reserveCapacity(rootExpressions.count)
        for root in rootExpressions {
            guard let index = nodeIndexes[root] else { return nil }
            encodedRoots.append(UInt64(index))
        }
        appendTable(encodedRoots, to: &words)
        words.append(UInt64(nodes.count))
        for node in nodes {
            var encodedChildren: [UInt64] = []
            encodedChildren.reserveCapacity(node.children.count)
            for child in node.children {
                guard let index = nodeIndexes[child] else { return nil }
                encodedChildren.append(UInt64(index))
            }
            words.append(contentsOf: [
                node.form,
                node.encodedID,
                node.name,
                node.binaryOp,
                node.localFlags,
                node.returnFlags,
                UInt64(encodedChildren.count),
            ])
            words.append(contentsOf: encodedChildren)
        }
        return words
    }
}
