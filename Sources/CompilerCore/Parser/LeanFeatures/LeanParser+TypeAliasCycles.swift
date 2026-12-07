extension LeanParser {
    static func typeAliasCycles(aliases: [(id: SymbolID, underlying: TypeID)], types: TypeSystem) -> [Int]? {
        guard !aliases.isEmpty else { return [] }
        var reachableTypes: [TypeID] = []
        var indexByType: [TypeID: UInt64] = [:]
        var input: [UInt64] = [UInt64(aliases.count), 0]

        func typeWord(_ type: TypeID) -> UInt64 {
            if let index = indexByType[type] { return index }
            reachableTypes.append(type)
            let index = UInt64(reachableTypes.count)
            indexByType[type] = index
            return index
        }

        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue)) + 1
        }

        func appendArguments(_ arguments: [TypeArg]) {
            for argument in arguments {
                switch argument {
                case let .invariant(type), let .out(type), let .in(type):
                    input.append(typeWord(type))
                case .star:
                    input.append(0)
                }
            }
        }

        for alias in aliases {
            input.append(symbolWord(alias.id))
            input.append(typeWord(alias.underlying))
        }

        var next = 0
        while next < reachableTypes.count {
            switch types.kind(of: reachableTypes[next]) {
            case let .classType(type):
                input.append(symbolWord(type.classSymbol))
                input.append(UInt64(type.args.count + type.enclosingTypeArgs.count))
                appendArguments(type.args)
                appendArguments(type.enclosingTypeArgs)
            case let .functionType(type):
                input.append(0)
                input.append(UInt64(type.contextReceivers.count + type.params.count + 2))
                for child in type.contextReceivers { input.append(typeWord(child)) }
                input.append(type.receiver.map(typeWord) ?? 0)
                for child in type.params { input.append(typeWord(child)) }
                input.append(typeWord(type.returnType))
            case let .intersection(parts):
                input.append(0)
                input.append(UInt64(parts.count))
                for child in parts { input.append(typeWord(child)) }
            case let .kClassType(type):
                input.append(0)
                input.append(1)
                input.append(typeWord(type.argument))
            default:
                input.append(0)
                input.append(0)
            }
            next += 1
        }
        input[1] = UInt64(reachableTypes.count)
        guard let result = runScan(TypeAliasCyclesInput(words: input)),
              result.valid != 0,
              result.cyclic.allSatisfy({ $0 < UInt64(aliases.count) })
        else { return nil }
        return result.cyclic.map(Int.init)
    }
}
