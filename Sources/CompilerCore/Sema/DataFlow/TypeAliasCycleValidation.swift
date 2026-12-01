extension DataFlowSemaPhase {
    func validateTypeAliasCycles(
        symbols: SymbolTable,
        types: TypeSystem,
        diagnostics: DiagnosticEngine
    ) {
        let aliases = symbols.symbols(ofKind: .typeAlias).compactMap { alias in
            symbols.typeAliasUnderlyingType(for: alias).map { (id: alias, underlying: $0) }
        }
        let indexByAlias = Dictionary(uniqueKeysWithValues: aliases.enumerated().map { ($0.element.id, $0.offset) })
        let graph = aliases.map {
            referencedTypeAliases(in: $0.underlying, indexByAlias: indexByAlias, types: types)
        }
        guard graph.contains(where: { !$0.isEmpty }) else { return }
        guard let cyclic = LeanParser.typeAliasCycles(in: graph) else {
            diagnostics.error(
                "KSWIFTK-SEMA-ALIAS-VALIDATION",
                "Lean typealias cycle validation is unavailable.",
                range: nil
            )
            return
        }
        for index in cyclic {
            diagnostics.error(
                "KSWIFTK-SEMA-ALIAS-CYCLE",
                "Cyclic typealias definition detected.",
                range: symbols.symbol(aliases[index].id)?.declSite
            )
        }
    }

    private func referencedTypeAliases(
        in underlying: TypeID,
        indexByAlias: [SymbolID: Int],
        types: TypeSystem
    ) -> [Int] {
        var references: Set<Int> = []
        var scannedTypes: Set<TypeID> = []
        var pending = [underlying]

        func appendProjectedTypes(_ arguments: [TypeArg]) {
            for argument in arguments {
                switch argument {
                case let .invariant(type), let .out(type), let .in(type):
                    pending.append(type)
                case .star:
                    break
                }
            }
        }

        while let current = pending.popLast() {
            guard scannedTypes.insert(current).inserted else { continue }
            switch types.kind(of: current) {
            case let .classType(type):
                if let index = indexByAlias[type.classSymbol] {
                    references.insert(index)
                }
                appendProjectedTypes(type.args)
                appendProjectedTypes(type.enclosingTypeArgs)
            case let .functionType(type):
                pending.append(contentsOf: type.contextReceivers)
                if let receiver = type.receiver { pending.append(receiver) }
                pending.append(contentsOf: type.params)
                pending.append(type.returnType)
            case let .intersection(parts):
                pending.append(contentsOf: parts)
            case let .kClassType(type):
                pending.append(type.argument)
            default:
                break
            }
        }
        return references.sorted()
    }
}

/// A typealias whose right-hand side mentions an alias declared *later* in the
/// same file is resolved before that alias has an underlying type, so the
/// nested reference survives unexpanded (`typealias Mw = (Name) -> Name;
/// typealias Name = String` leaves `Name` inside the function type). Expand
/// those references once every alias header is known so both declaration
/// orders yield the same underlying type.
extension DataFlowSemaPhase {
    func normalizeNestedTypeAliasUnderlyingTypes(symbols: SymbolTable, types: TypeSystem) {
        for aliasID in symbols.symbols(ofKind: .typeAlias) {
            guard let underlying = symbols.typeAliasUnderlyingType(for: aliasID) else { continue }
            let normalized = expandNestedTypeAliases(
                in: underlying, inProgress: [aliasID], depth: 0, symbols: symbols, types: types
            )
            if normalized != underlying {
                symbols.setTypeAliasUnderlyingType(normalized, for: aliasID)
            }
        }
    }

    func expandNestedTypeAliases(
        in typeID: TypeID,
        inProgress: Set<SymbolID>,
        depth: Int,
        symbols: SymbolTable,
        types: TypeSystem
    ) -> TypeID {
        guard depth < TypeCheckHelpers.maxAliasExpansionDepth else { return typeID }
        func expand(_ type: TypeID) -> TypeID {
            expandNestedTypeAliases(
                in: type, inProgress: inProgress, depth: depth + 1, symbols: symbols, types: types
            )
        }
        func expandArg(_ arg: TypeArg) -> TypeArg {
            switch arg {
            case let .invariant(inner): .invariant(expand(inner))
            case let .out(inner): .out(expand(inner))
            case let .in(inner): .in(expand(inner))
            case .star: .star
            }
        }
        switch types.kind(of: typeID) {
        case let .classType(classType):
            let newArgs = classType.args.map(expandArg)
            let newEnclosingTypeArgs = classType.enclosingTypeArgs.map(expandArg)
            if symbols.symbol(classType.classSymbol)?.kind == .typeAlias {
                guard !inProgress.contains(classType.classSymbol),
                      let resolved = resolveTypeAliasUnderlying(
                          classType.classSymbol, symbols: symbols, types: types,
                          typeArgs: newArgs, visited: []
                      )
                else { return typeID }
                var nested = inProgress
                nested.insert(classType.classSymbol)
                let expanded = expandNestedTypeAliases(
                    in: resolved, inProgress: nested, depth: depth + 1, symbols: symbols, types: types
                )
                return classType.nullability == .nullable ? applyNullability(expanded, types: types) : expanded
            }
            if newArgs == classType.args && newEnclosingTypeArgs == classType.enclosingTypeArgs { return typeID }
            return types.make(.classType(ClassType(
                classSymbol: classType.classSymbol,
                args: newArgs,
                enclosingTypeArgs: newEnclosingTypeArgs,
                nullability: classType.nullability
            )))
        case let .functionType(functionType):
            let contextReceivers = functionType.contextReceivers.map(expand)
            let receiver = functionType.receiver.map(expand)
            let params = functionType.params.map(expand)
            let returnType = expand(functionType.returnType)
            if contextReceivers == functionType.contextReceivers, receiver == functionType.receiver,
               params == functionType.params, returnType == functionType.returnType
            {
                return typeID
            }
            return types.make(.functionType(FunctionType(
                contextReceivers: contextReceivers, receiver: receiver, params: params,
                returnType: returnType, isSuspend: functionType.isSuspend,
                isCallableReference: functionType.isCallableReference, nullability: functionType.nullability
            )))
        case let .intersection(parts):
            let newParts = parts.map(expand)
            return newParts == parts ? typeID : types.make(.intersection(newParts))
        default:
            return typeID
        }
    }
}
