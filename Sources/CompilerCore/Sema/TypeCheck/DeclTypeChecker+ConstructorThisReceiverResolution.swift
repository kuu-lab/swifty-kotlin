extension DeclTypeChecker {
    func companionHeaderDelegationContext(
        superclassSymbol: SymbolID,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> (ctx: TypeInferenceContext, locals: LocalBindings) {
        let sema = ctx.sema
        guard let companion = sema.symbols.companionObjectSymbol(for: superclassSymbol) else {
            return (ctx, locals)
        }
        let companionType = sema.symbols.propertyType(for: companion)
            ?? sema.types.make(.classType(ClassType(
                classSymbol: companion,
                args: [],
                nullability: .nonNull
            )))
        var delegationLocals = locals
        delegationLocals[ctx.interner.intern("this")] = (
            type: companionType,
            symbol: companion,
            isMutable: false,
            isInitialized: true
        )
        let delegationCtx = ctx.copying(implicitReceiverType: .some(nil))
            .withOuterReceiver(
                label: sema.symbols.symbol(companion)?.name
                    ?? ctx.interner.intern("Companion"),
                type: companionType
            )
        return (delegationCtx, delegationLocals)
    }

    func contextualConstructorThisArgumentReceivers(
        args: [CallArgument],
        argTypes: [TypeID],
        candidates: [SymbolID],
        targetType: TypeID?,
        callRange: SourceRange,
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> [SymbolID: [Int: (type: TypeID, symbol: SymbolID?)]] {
        let thisArgumentIndices = args.indices.filter { index in
            guard !args[index].isSpread,
                  case .thisRef(label: nil, _) = ctx.ast.arena.expr(args[index].expr)
            else { return false }
            return true
        }
        guard !thisArgumentIndices.isEmpty, !candidates.isEmpty else { return [:] }

        let sema = ctx.sema
        guard let receivers = constructorThisReceiverTower(ctx: ctx, locals: locals) else {
            LeanParser.reportUnavailable(sema.diagnostics, at: callRange)
            return [:]
        }
        guard !receivers.isEmpty else { return [:] }
        let nonNullableReceiverTypes = receivers.map { sema.types.makeNonNullable($0.type) }

        let callArgs = zip(args, argTypes).map { argument, type in
            CallArg.source(argument, type: type, callRange: callRange, ast: ctx.ast)
        }
        var result: [SymbolID: [Int: (type: TypeID, symbol: SymbolID?)]] = [:]
        for candidate in candidates {
            guard let signature = sema.symbols.functionSignature(for: candidate),
                  let parameterMapping = ctx.resolver.buildParameterMapping(
                      signature: signature,
                      callArgs: callArgs,
                      symbols: sema.symbols,
                      typeSystem: sema.types
                  )
            else { continue }

            for argumentIndex in thisArgumentIndices {
                guard let parameterIndex = parameterMapping[argumentIndex],
                      signature.parameterTypes.indices.contains(parameterIndex)
                else { continue }

                let parameterType = instantiatedConstructorParameterType(
                    signature.parameterTypes[parameterIndex],
                    candidate: candidate,
                    targetType: targetType,
                    ctx: ctx
                )
                let nonNullableParameterType = sema.types.makeNonNullable(parameterType)
                let compatibility: [UInt8] = nonNullableReceiverTypes.map {
                    sema.types.isSubtype($0, nonNullableParameterType) ? 1 : 0
                }
                guard let selected = LeanParser.firstCompatibleConstructorThisReceiver(compatibility) else {
                    LeanParser.reportUnavailable(sema.diagnostics, at: callRange)
                    return [:]
                }
                if let selected {
                    result[candidate, default: [:]][argumentIndex] = receivers[selected]
                }
            }
        }
        return result
    }

    private typealias ConstructorThisReceiver = (type: TypeID, symbol: SymbolID?)

    private func constructorThisReceiverTower(
        ctx: TypeInferenceContext,
        locals: LocalBindings
    ) -> [ConstructorThisReceiver]? {
        let sema = ctx.sema
        let thisLocal = locals[ctx.interner.intern("this")]
        var sources: [ConstructorThisReceiver?] = [
            thisLocal.map { ($0.type, $0.symbol) },
            ctx.implicitReceiverType.map { ($0, nil) },
        ]
        sources.append(contentsOf: ctx.implicitReceiverStack.map { ($0.type, $0.symbol) })
        sources.append(contentsOf: ctx.outerReceiverTypes.map { receiver in
            receiver.symbol.map { (receiver.type, $0) }
        })

        func companionReceiver(for type: TypeID) -> ConstructorThisReceiver? {
            guard let owner = driver.helpers.nominalSymbol(of: type, types: sema.types),
                  let companion = sema.symbols.companionObjectSymbol(for: owner)
            else { return nil }
            let companionType = sema.symbols.propertyType(for: companion)
                ?? sema.types.make(.classType(ClassType(
                    classSymbol: companion,
                    args: [],
                    nullability: .nonNull
                )))
            return (companionType, companion)
        }

        let companions = sources.map { $0.flatMap { companionReceiver(for: $0.type) } }
        let types = zip(sources, companions).map { ($0?.type, $1?.type) }
        guard let offsets = LeanParser.constructorThisReceiverOffsets(
            sources: types,
            implicitStackCount: ctx.implicitReceiverStack.count,
            errorType: sema.types.errorType
        ) else { return nil }
        return offsets.compactMap { offset in
            let row = offset / 2
            return offset.isMultiple(of: 2) ? sources[row] : companions[row]
        }
    }

    private func instantiatedConstructorParameterType(
        _ parameterType: TypeID,
        candidate: SymbolID,
        targetType: TypeID?,
        ctx: TypeInferenceContext
    ) -> TypeID {
        let sema = ctx.sema
        guard let targetType,
              let owner = sema.symbols.parentSymbol(for: candidate),
              case let .classType(ownerClassType) = sema.types.kind(of: targetType),
              ownerClassType.classSymbol == owner
        else { return parameterType }

        let ownerParameters = sema.types.allTypeParameterSymbols(for: owner)
        let ownerArguments = sema.types.allTypeArguments(for: ownerClassType)
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(ownerParameters)
        var substitution: [TypeVarID: TypeID] = [:]
        for (parameter, argument) in zip(ownerParameters, ownerArguments) {
            guard let variable = typeVarBySymbol[parameter] else { continue }
            switch argument {
            case let .invariant(type), let .in(type), let .out(type):
                substitution[variable] = type
            case .star:
                continue
            }
        }
        return sema.types.substituteTypeParameters(
            in: parameterType,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }
}
