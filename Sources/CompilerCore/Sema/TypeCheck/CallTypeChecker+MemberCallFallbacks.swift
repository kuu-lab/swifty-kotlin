
extension CallTypeChecker {
    private enum CommonMemberCallFallback {
        case collection
        case array
        case range
    }

    func tryCommonMemberCallFallbacks(
        _ request: MemberCallInferenceRequest,
        isClassNameReceiver: Bool,
        collectionFallbackFirst: Bool,
        admitNominalIterableReceiver: Bool,
        locals: inout LocalBindings
    ) -> TypeID? {
        let fallbackOrder: [CommonMemberCallFallback] = [.collection, .array, .range]

        for fallback in fallbackOrder {
            let fallbackType: TypeID?
            switch fallback {
            case .collection:
                fallbackType = tryCollectionMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    expectedType: request.expectedType,
                    admitNominalIterableReceiver: admitNominalIterableReceiver,
                    locals: &locals
                )
            case .array:
                fallbackType = tryArrayMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            case .range:
                fallbackType = tryRangeMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
                    locals: &locals
                )
            }
            if let fallbackType {
                return fallbackType
            }
        }
        return nil
    }

    func tryNativePlacementAllocExtensionFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        explicitTypeArgs: [TypeID],
        ctx: TypeInferenceContext
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)
        guard !isClassNameReceiver,
              args.isEmpty,
              explicitTypeArgs.count == 1,
              let typeArg = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs),
              calleeName == knownNames.alloc
        else {
            return nil
        }

        let cinteropPkg = [interner.intern("kotlinx"), interner.intern("cinterop")]
        guard let nativePlacementSymbol = sema.symbols.lookup(
            fqName: cinteropPkg + [interner.intern("NativePlacement")]
        ) else {
            return nil
        }
        let nativePlacementType = sema.types.make(.classType(ClassType(
            classSymbol: nativePlacementSymbol,
            args: [],
            nullability: .nonNull
        )))
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard sema.types.isSubtype(nonNullReceiverType, nativePlacementType) else {
            return nil
        }

        let allocFQName = cinteropPkg + [interner.intern("alloc")]
        guard let chosen = sema.symbols.lookupAll(fqName: allocFQName).first(where: { candidate in
            guard let signature = sema.symbols.functionSignature(for: candidate) else {
                return false
            }
            return signature.receiverType == nativePlacementType
                && signature.parameterTypes.isEmpty
                && signature.typeParameterSymbols.count == 1
        }) else {
            return nil
        }

        sema.bindings.bindCall(
            id,
            binding: CallBinding(
                chosenCallee: chosen,
                substitutedTypeArguments: [typeArg],
                parameterMapping: [:]
            )
        )
        sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
        let finalType = safeCall ? sema.types.makeNullable(typeArg) : typeArg
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

}
