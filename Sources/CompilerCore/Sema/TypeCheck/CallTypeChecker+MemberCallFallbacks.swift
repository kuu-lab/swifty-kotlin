
extension CallTypeChecker {
    private enum CommonMemberCallFallback {
        case collection
        case string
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
        let fallbackOrder: [CommonMemberCallFallback] = collectionFallbackFirst
            ? [.collection, .string, .array, .range]
            : [.string, .collection, .array, .range]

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
            case .string:
                fallbackType = tryStringMemberFallback(
                    request.id,
                    calleeName: request.calleeName,
                    isClassNameReceiver: isClassNameReceiver,
                    safeCall: request.safeCall,
                    receiverID: request.receiverID,
                    args: request.args,
                    ctx: request.ctx,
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

    func tryStringMemberFallback(
        _ id: ExprID,
        calleeName: InternedString,
        isClassNameReceiver: Bool,
        safeCall: Bool,
        receiverID: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: inout LocalBindings
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        guard !isClassNameReceiver else {
            return nil
        }
        let receiverType = sema.bindings.exprTypes[receiverID] ?? sema.types.anyType
        guard sema.types.isSubtype(sema.types.makeNonNullable(receiverType), sema.types.stringType) else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        let regexType = sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("text"),
            interner.intern("Regex"),
        ]).map {
            sema.types.make(.classType(ClassType(classSymbol: $0, args: [], nullability: .nonNull)))
        }
        let listStringType: TypeID = if let listSymbol = sema.symbols.lookupNominal(fqName: [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("List"),
        ]) {
            sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.out(sema.types.stringType)],
                nullability: .nonNull
            )))
        } else {
            sema.types.anyType
        }

        let resultType: TypeID? = switch (calleeName, args.count) {
        case (knownNames.matches, 1):
            sema.types.booleanType
        default:
            nil
        }
        guard let resultType else {
            return nil
        }

        if args.indices.contains(0), let regexType {
            let expectedType = calleeName == knownNames.matches
                ? regexType
                : nil
            if let expectedType {
                _ = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals, expectedType: expectedType)
            }
        }

        let finalType = safeCall ? sema.types.makeNullable(resultType) : resultType
        sema.bindings.bindExprType(id, type: finalType)
        return finalType
    }

}
