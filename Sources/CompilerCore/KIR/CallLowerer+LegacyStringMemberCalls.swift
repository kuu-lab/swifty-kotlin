extension CallLowerer {

    func lowerLegacySingleArgStringMemberCall(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner,
        selectedCallee: SymbolID?,
        loweredReceiverID: KIRExprID,
        loweredArgIDs: [KIRExprID],
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.count == 1 else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard sema.types.isSubtype(nonNullReceiverType, sema.types.stringType) else { return nil }

        let hasSourceBackedExtension = selectedCallee.map {
            sema.symbols.isSourceBackedSymbol($0)
                && !sema.symbols.isSyntheticStubSymbol($0)
                && sema.symbols.functionSignature(for: $0)?.receiverType != nil
        } ?? false
        guard !hasSourceBackedExtension else { return nil }
        let knownNames = KnownCompilerNames(interner: interner)
        let runtimeCallee: String
        if calleeName == interner.intern("toRegex") {
            let argType = sema.bindings.exprTypes[args[0].expr]
            let isSetArg: Bool = {
                guard let argType,
                      let (_, symbol) = resolveClassTypeSymbol(argType, sema: sema)
                else { return false }
                return knownNames.isSetLikeSymbol(symbol)
            }()
            runtimeCallee = isSetArg ? "__kk_string_toRegex_with_options_flat" : "__kk_string_toRegex_with_option_flat"
        } else if calleeName == knownNames.contains,
                  isRegexLikeType(sema.bindings.exprTypes[args[0].expr] ?? sema.types.anyType, sema: sema, interner: interner)
        {
            runtimeCallee = "__kk_string_contains_regex_flat"
        } else {
            return nil
        }
        instructions.append(.call(
            callee: interner.intern(runtimeCallee),
            arguments: [loweredReceiverID, loweredArgIDs[0]],
            result: result,
            canThrow: false
        ))
        return result
    }

    func lowerLegacyRegexMemberCall(
        receiverExpr: ExprID,
        calleeName: InternedString,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner,
        chosenBase64Callee: SymbolID?,
        loweredReceiverID: KIRExprID,
        normalizedArgIDs: [KIRExprID],
        result: KIRExprID,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard args.count == 1 else { return nil }
        let receiverType = sema.bindings.exprTypes[receiverExpr] ?? sema.types.anyType
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let isSourceBackedRegexCall = chosenBase64Callee.map {
            sema.symbols.isSourceBackedSymbol($0)
        } ?? false
        if isRegexLikeType(nonNullReceiverType, sema: sema, interner: interner),
           !isSourceBackedRegexCall
        {
            let usesStringFlatABI: Bool = {
                guard let argumentType = sema.bindings.exprTypes[args[0].expr] else {
                    return false
                }
                return sema.types.isSubtype(
                    sema.types.makeNonNullable(argumentType),
                    sema.types.stringType
                )
            }()
            let findName = interner.intern("find")
            let findAllName = interner.intern("findAll")
            let runtimeCallee: String? = switch calleeName {
            case findName:
                usesStringFlatABI ? "__kk_regex_find_flat" : nil
            case findAllName:
                usesStringFlatABI ? "__kk_regex_findAll_flat" : nil
            default:
                nil
            }
            if let runtimeCallee {
                instructions.append(.call(
                    callee: interner.intern(runtimeCallee),
                    arguments: [loweredReceiverID] + normalizedArgIDs,
                    result: result,
                    canThrow: false
                ))
                return result
            }
        }
        return nil
    }

}
