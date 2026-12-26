extension CallTypeChecker {
    private func nominalTypeOrAny(
        _ fqName: [InternedString],
        args: @autoclosure () -> [TypeArg],
        symbols: SymbolTable,
        types: TypeSystem
    ) -> TypeID {
        guard let symbol = symbols.lookupNominal(fqName: fqName) else {
            return types.anyType
        }
        return types.make(.classType(ClassType(
            classSymbol: symbol, args: args(), nullability: .nonNull
        )))
    }

    func makeSyntheticListType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let listFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("List"),
        ]
        return nominalTypeOrAny(listFQName, args: [.out(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticIterableType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let iterableFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Iterable"),
        ]
        // Fall back to Any rather than List<Char> to avoid granting
        // list-only members (e.g. get()) to the iterable result type.
        return nominalTypeOrAny(iterableFQName, args: [.out(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticArrayType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let arrayFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("Array"),
        ]
        return nominalTypeOrAny(arrayFQName, args: [.invariant(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticPrimitiveArrayType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        arrayName: InternedString
    ) -> TypeID {
        let arrayFQName: [InternedString] = [
            interner.intern("kotlin"),
            arrayName,
        ]
        return nominalTypeOrAny(arrayFQName, args: [], symbols: symbols, types: types)
    }

    func makeSyntheticSequenceType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let sequenceFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("sequences"),
            interner.intern("Sequence"),
        ]
        return nominalTypeOrAny(sequenceFQName, args: [.out(elementType)], symbols: symbols, types: types)
    }

    func inferSyntheticMapKeyValueTypes(
        from argTypes: [TypeID],
        ctx: TypeInferenceContext
    ) -> (keyType: TypeID, valueType: TypeID)? {
        let sema = ctx.sema
        let interner = ctx.interner
        let pairFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("Pair"),
        ]
        guard let pairSymbol = sema.symbols.lookupNominal(fqName: pairFQName) else {
            return nil
        }

        var keyTypes: [TypeID] = []
        var valueTypes: [TypeID] = []
        for type in argTypes {
            guard case let .classType(classType) = sema.types.kind(of: type),
                  classType.classSymbol == pairSymbol,
                  classType.args.count == 2
            else {
                return nil
            }
            func projected(_ arg: TypeArg) -> TypeID {
                switch arg {
                case let .invariant(t), let .out(t), let .in(t):
                    return t
                case .star:
                    return sema.types.anyType
                }
            }
            keyTypes.append(projected(classType.args[0]))
            valueTypes.append(projected(classType.args[1]))
        }

        guard !keyTypes.isEmpty, !valueTypes.isEmpty else {
            return nil
        }
        return (sema.types.lub(keyTypes), sema.types.lub(valueTypes))
    }

    func inferMapTypeArgumentsFromConstructorArgument(
        from argTypes: [TypeID],
        ctx: TypeInferenceContext
    ) -> (keyType: TypeID, valueType: TypeID)? {
        guard argTypes.count == 1,
              case let .classType(argumentClass) = ctx.sema.types.kind(of: argTypes[0])
        else {
            return nil
        }
        let interner = ctx.interner
        let mapSymbol = ctx.sema.symbols.lookupNominal(fqName: [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Map"),
        ])
        guard let mapSymbol,
              let mapArgs = ctx.sema.types.liftedNominalSupertypeArgs(
                  from: argumentClass.classSymbol,
                  childArgs: argumentClass.args,
                  to: mapSymbol
              ),
              mapArgs.count == 2
        else {
            return nil
        }

        func projected(_ arg: TypeArg) -> TypeID {
            switch arg {
            case let .invariant(type), let .in(type), let .out(type):
                return type
            case .star:
                return ctx.sema.types.anyType
            }
        }
        return (projected(mapArgs[0]), projected(mapArgs[1]))
    }

    func makeSyntheticMutableListType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let mutableListFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableList"),
        ]
        return nominalTypeOrAny(mutableListFQName, args: [.invariant(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticListConstructorType(
        name: String,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let fqName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern(name),
        ]
        guard let classSymbol = symbols.lookupNominal(fqName: fqName),
              symbols.symbol(classSymbol)?.kind == .class
        else {
            return makeSyntheticMutableListType(
                symbols: symbols,
                types: types,
                interner: interner,
                elementType: elementType
            )
        }
        return types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [.invariant(elementType)],
            nullability: .nonNull
        )))
    }

    func makeSyntheticSetType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let setFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Set"),
        ]
        return nominalTypeOrAny(setFQName, args: [.out(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticMutableSetType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let mutableSetFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableSet"),
        ]
        return nominalTypeOrAny(mutableSetFQName, args: [.invariant(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticHashSetType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let hashSetFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("HashSet"),
        ]
        return nominalTypeOrAny(hashSetFQName, args: [.invariant(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticLinkedHashSetType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        let linkedHashSetFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("LinkedHashSet"),
        ]
        return nominalTypeOrAny(linkedHashSetFQName, args: [.invariant(elementType)], symbols: symbols, types: types)
    }

    func makeSyntheticMapType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        keyType: TypeID,
        valueType: TypeID
    ) -> TypeID {
        let mapFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("Map"),
        ]
        return nominalTypeOrAny(mapFQName, args: [.invariant(keyType), .out(valueType)], symbols: symbols, types: types)
    }

    func makeSyntheticMutableMapType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        keyType: TypeID,
        valueType: TypeID
    ) -> TypeID {
        let mapFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("MutableMap"),
        ]
        return nominalTypeOrAny(mapFQName, args: [.invariant(keyType), .invariant(valueType)], symbols: symbols, types: types)
    }

    func makeSourceBackedHashMapType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        keyType: TypeID,
        valueType: TypeID
    ) -> TypeID {
        let hashMapFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("HashMap"),
        ]
        return nominalTypeOrAny(hashMapFQName, args: [.invariant(keyType), .invariant(valueType)], symbols: symbols, types: types)
    }

    func makeSourceBackedLinkedHashMapType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        keyType: TypeID,
        valueType: TypeID
    ) -> TypeID {
        let linkedHashMapFQName: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("LinkedHashMap"),
        ]
        return nominalTypeOrAny(linkedHashMapFQName, args: [.invariant(keyType), .invariant(valueType)], symbols: symbols, types: types)
    }

    func applyContractEffects(
        id: ExprID,
        chosen: SymbolID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        applyContractCallsInPlaceEffects(id: id, chosen: chosen, args: args, ctx: ctx, locals: &locals)
        let sema = ctx.sema
        let implications = sema.symbols.contractImplicationEffects(for: chosen)
        if !implications.isEmpty {
            if implications.contains(where: { $0.returnCondition == .normally }) {
                let state = ctx.dataFlow.applyContractImplications(
                    id, result: .normally, base: ctx.flowState.includingMembers(from: locals),
                    locals: locals,
                    ast: ctx.ast, sema: sema, interner: ctx.interner, scope: ctx.scope
                )
                driver.exprChecker.applyFlowStateToLocals(state, locals: &locals, sema: sema)
            }
            return
        }
        guard let signature = sema.symbols.functionSignature(for: chosen) else {
            return
        }
        let parameterIndex: Int
        if let effect = sema.symbols.contractNonNullEffect(for: chosen),
           effect.appliesOnAnyReturn,
           let index = signature.valueParameterSymbols.firstIndex(of: effect.parameterSymbol),
           index < args.count,
           index < signature.parameterTypes.count
        {
            parameterIndex = index
        } else if let effect = sema.symbols.contractConditionEffect(for: chosen),
                  effect.returnsValue == nil,
                  effect.conditionParameterIndex < args.count,
                  effect.conditionParameterIndex < signature.parameterTypes.count
        {
            parameterIndex = effect.conditionParameterIndex
        } else {
            return
        }
        guard let argumentIndex = sema.bindings.callBinding(for: id)?.parameterMapping.first(where: { $0.value == parameterIndex })?.key,
              args.indices.contains(argumentIndex) else { return }
        let conditionExpr = args[argumentIndex].expr
        let narrowedState: DataFlowState
        if signature.parameterTypes[parameterIndex] == sema.types.booleanType {
            let branch = ctx.dataFlow.branchOnCondition(
                conditionExpr,
                base: ctx.flowState.includingMembers(from: locals),
                locals: locals,
                ast: ctx.ast,
                sema: sema,
                interner: ctx.interner,
                scope: ctx.scope
            )
            narrowedState = branch.trueState
        } else {
            narrowedState = ctx.dataFlow.narrowNonNull(
                conditionExpr,
                base: ctx.flowState.includingMembers(from: locals),
                locals: locals,
                ast: ctx.ast,
                sema: sema,
                interner: ctx.interner
            )
        }
        driver.exprChecker.applyFlowStateToLocals(
            narrowedState,
            locals: &locals,
            sema: sema
        )
    }

    private func applyContractCallsInPlaceEffects(
        id: ExprID,
        chosen: SymbolID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) {
        let sema = ctx.sema
        let effects = sema.symbols.contractCallsInPlaceEffects(for: chosen)
        guard !effects.isEmpty,
              let signature = sema.symbols.functionSignature(for: chosen),
              let callBinding = sema.bindings.callBinding(for: id)
        else {
            return
        }

        let isSafeCall = if case .safeMemberCall = ctx.ast.arena.expr(id) { true } else { false }
        let initializedSymbols = Set(LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: isSafeCall,
            parameterSymbols: signature.valueParameterSymbols,
            parameterMapping: callBinding.parameterMapping,
            effects: effects,
            initializedByArgument: args.map {
                sema.bindings.contractCallsInPlaceInitializedSymbols(for: $0.expr)
            }
        ))
        guard !initializedSymbols.isEmpty else { return }
        for (name, local) in locals where !local.isInitialized && initializedSymbols.contains(local.symbol) {
            locals[name] = (local.type, local.symbol, local.isMutable, true)
        }
    }
}
