extension LeanVirtualCallPlanner.Plan {
    package func erasedReceiverErasure(
        _ receiver: TypeID,
        types: TypeSystem,
        symbols: SymbolTable
    ) -> TypeID? {
        guard case .vtable = dispatch else { return nil }

        let roots: [TypeID]
        let isIntersection: Bool
        switch types.kind(of: receiver) {
        case .typeParam:
            roots = [receiver]
            isIntersection = false
        case let .intersection(parts):
            roots = parts
            isIntersection = true
        default:
            return nil
        }

        var nodes: [TypeID] = []
        var indices: [TypeID: UInt64] = [:]
        func register(_ type: TypeID) -> UInt64 {
            if let index = indices[type] { return index }
            nodes.append(type)
            let index = UInt64(nodes.count)
            indices[type] = index
            return index
        }

        var words = roots.map(register)
        var cursor = 0
        while cursor < nodes.count {
            let type = nodes[cursor]
            cursor += 1
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                let isReified = symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true
                let isNullable = parameter.nullability == .nullable
                let kind: UInt64 = (isReified ? 4 : 2) + (isNullable ? 1 : 0)
                let bound = symbols.typeParameterUpperBounds(for: parameter.symbol).first
                let boundIndex = bound.map(register) ?? 0
                let nullableBoundIndex = isNullable ? (bound.map { register(types.makeNullable($0)) } ?? 0) : 0
                words.append(contentsOf: [
                    kind, UInt64(UInt32(bitPattern: parameter.symbol.rawValue)), boundIndex, nullableBoundIndex,
                ])
            case .any(.nonNull):
                words.append(contentsOf: [1, 0, 0, 0])
            default:
                words.append(contentsOf: [0, 0, 0, 0])
            }
        }

        let erasure = requireLeanResult(LeanParser.runScan(ErasedVirtualReceiverErasureInput(
            words: words, rootCount: UInt64(roots.count), isIntersection: isIntersection ? 1 : 0
        )))
        guard erasure.index != 0 else { return nil }
        return nodes[Int(erasure.index - 1)]
    }
}

extension LeanVirtualCallPlanner {
    package static func needsErasedReceiverCheckcast(
        erasure: TypeID,
        owner: SemanticSymbol,
        types: TypeSystem
    ) -> Bool {
        func needsCheckcast(erasureCoversOwner: Bool) -> Bool {
            let input = ErasedVirtualReceiverCheckcastInput(
                hasName: owner.fqName.isEmpty ? 0 : 1,
                isEnum: owner.kind == .enumClass ? 1 : 0,
                isInterface: owner.kind == .interface ? 1 : 0,
                isSynthetic: owner.flags.contains(.synthetic) ? 1 : 0,
                erasureCoversOwner: erasureCoversOwner ? 1 : 0
            )
            return requireLeanResult(LeanParser.bindings?.scalars.erasedVirtualReceiverCheckcast.call(input)).needed != 0
        }

        guard needsCheckcast(erasureCoversOwner: false) else { return false }
        let ownerType = types.make(.classType(ClassType(classSymbol: owner.id)))
        return needsCheckcast(erasureCoversOwner: types.isSubtype(erasure, ownerType))
    }
}
