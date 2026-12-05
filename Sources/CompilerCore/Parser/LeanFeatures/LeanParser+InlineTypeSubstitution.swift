extension LeanParser {
    private static let inlineTypeSubstitutionEntry = featureSymbol(
        "kswiftk_lean_batch_inline_type_substitution", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineTypeSubstitutions(
        _ pairs: [(TypeID, TypeID)],
        types: TypeSystem,
        typeVarBySymbol: [SymbolID: TypeVarID],
        variableCount: Int
    ) -> [TypeVarID: TypeID]? {
        var nodes: [TypeID] = []
        var nodeIndices: [TypeID: UInt64] = [:]
        func index(of type: TypeID) -> UInt64 {
            if let existing = nodeIndices[type] { return existing }
            let index = UInt64(nodes.count)
            nodeIndices[type] = index
            nodes.append(type)
            return index
        }

        var input: [UInt64] = [0, UInt64(variableCount), UInt64(pairs.count)]
        for (expected, actual) in pairs {
            input.append(index(of: expected))
            input.append(index(of: actual))
        }

        var nextNode = 0
        while nextNode < nodes.count {
            let type = nodes[nextNode]
            nextNode += 1
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                if let variable = typeVarBySymbol[parameter.symbol] {
                    input.append(contentsOf: [1, UInt64(variable.rawValue)])
                } else {
                    input.append(0)
                }
            case let .classType(nominal):
                input.append(contentsOf: [2, UInt64(UInt32(bitPattern: nominal.classSymbol.rawValue)), UInt64(nominal.args.count)])
                for argument in nominal.args {
                    switch argument {
                    case let .invariant(payload), let .in(payload), let .out(payload):
                        input.append(index(of: payload))
                    case .star:
                        input.append(.max)
                    }
                }
            case let .functionType(function):
                input.append(contentsOf: [3, function.receiver.map { index(of: $0) } ?? .max, UInt64(function.params.count)])
                for parameter in function.params {
                    input.append(index(of: parameter))
                }
                input.append(index(of: function.returnType))
            case let .kClassType(kClass):
                input.append(contentsOf: [4, index(of: kClass.argument)])
            case .intersection:
                let nonNullable = types.makeNonNullable(type)
                switch types.kind(of: nonNullable) {
                case .classType, .functionType, .kClassType:
                    input.append(contentsOf: [5, index(of: nonNullable)])
                default:
                    input.append(0)
                }
            default:
                input.append(0)
            }
        }
        input[0] = UInt64(nodes.count)

        guard case let .success(output) = LeanBatchCall.invoke(
            inlineTypeSubstitutionEntry, input: input, outputCapacity: variableCount
        ), output.count == variableCount else { return nil }

        var substitution: [TypeVarID: TypeID] = [:]
        for (variable, node) in output.enumerated() where node != .max {
            guard node < UInt64(nodes.count) else { return nil }
            substitution[TypeVarID(rawValue: Int32(variable))] = nodes[Int(node)]
        }
        return substitution
    }
}
