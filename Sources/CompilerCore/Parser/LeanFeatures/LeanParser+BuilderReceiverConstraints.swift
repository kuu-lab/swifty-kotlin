extension LeanParser {
    private static let builderReceiverSessionBinding = BuilderReceiverSessionScalar(resolve: resolveFeatureSymbol)

    static func builderReceiverSessionIsOpen(finalized: Bool, classTypeParameterCount: Int? = nil) -> Bool {
        let input = BuilderReceiverSessionInput(
            finalized: finalized ? 1 : 0,
            memberExtension: classTypeParameterCount == nil ? 0 : 1,
            classParameters: UInt64(clamping: classTypeParameterCount ?? 0)
        )
        return requireLeanResult(builderReceiverSessionBinding?.call(input)).isOpen == 1
    }

    static func builderReceiverReferencesSession(
        _ receiver: TypeID,
        variables: [SymbolID: TypeVarID],
        types: TypeSystem
    ) -> Bool {
        var symbols = variables.keys.map { builderReceiverWord($0.rawValue) }
        symbols += builderReceiverParameters(in: receiver, includingThrows: false, types: types)
        let input = BuilderReceiverVariableReferencesInput(
            symbols: symbols,
            sessionSymbolCount: UInt64(variables.count)
        )
        return requireLeanResult(runScan(input)).referenced
    }

    static func selectBuilderReceiverConstraints(
        _ constraints: [VariableConstraint],
        variables: [SymbolID: TypeVarID],
        types: TypeSystem
    ) -> [VariableConstraint]? {
        var words = variables.keys.map { builderReceiverWord($0.rawValue) }
        words += variables.values.map { builderReceiverWord($0.rawValue) }
        // Each row stores both lengths, followed by direct variable IDs and parameter tokens.
        for constraint in constraints {
            var directVariables: [UInt64] = []
            var parameters: [UInt64] = []
            for operand in [constraint.left, constraint.right] {
                switch operand {
                case let .variable(variable):
                    directVariables.append(builderReceiverWord(variable.rawValue))
                case let .type(type):
                    parameters += builderReceiverParameters(in: type, includingThrows: true, types: types)
                }
            }
            words.append(UInt64(directVariables.count))
            words.append(UInt64(parameters.count))
            words += directVariables
            words += parameters
        }

        let input = BuilderReceiverConstraintSelectionInput(
            words: words,
            sessionSymbolCount: UInt64(variables.count),
            sessionVariableCount: UInt64(variables.count),
            constraintCount: UInt64(constraints.count)
        )
        let result = requireLeanResult(runScan(input))
        precondition(result.valid)
        guard !result.indices.isEmpty else { return nil }
        return result.indices.map { constraints[Int($0)] }
    }

    private static func builderReceiverWord(_ rawValue: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: rawValue))
    }

    private static func builderReceiverParameters(
        in root: TypeID,
        includingThrows: Bool,
        types: TypeSystem
    ) -> [UInt64] {
        var parameters: [UInt64] = []
        var pending = [root]
        var visited: Set<TypeID> = []
        while let type = pending.popLast() {
            guard visited.insert(type).inserted else { continue }
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                let symbol = builderReceiverWord(parameter.symbol.rawValue)
                // Bit 32 carries capture state independently of the signed symbol ID.
                parameters.append(symbol | (parameter.capture == nil ? 0 : 1 << 32))
            case let .classType(classType):
                for argument in types.allTypeArguments(for: classType) {
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        pending.append(inner)
                    case .star:
                        break
                    }
                }
            case let .functionType(function):
                pending += function.contextReceivers
                if let receiver = function.receiver {
                    pending.append(receiver)
                }
                pending += function.params
                pending.append(function.returnType)
                if includingThrows {
                    pending += function.throws
                }
            case let .intersection(parts):
                pending += parts
            case let .kClassType(kClassType):
                pending.append(kClassType.argument)
            default:
                break
            }
        }
        return parameters
    }
}
