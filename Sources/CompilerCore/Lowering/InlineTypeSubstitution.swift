struct InlineTypeSubstitution {
    let substitution: [TypeVarID: TypeID]
    let typeVarBySymbol: [SymbolID: TypeVarID]

    static func build(
        inlineTarget: KIRFunction,
        arguments: [KIRExprID],
        resultType: TypeID?,
        module: KIRModule,
        ctx: KIRContext
    ) -> InlineTypeSubstitution? {
        guard let sema = ctx.sema,
              let signature = sema.symbols.functionSignature(for: inlineTarget.symbol),
              !signature.typeParameterSymbols.isEmpty
        else {
            return nil
        }

        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let typePairs = zip(inlineTarget.params, arguments).compactMap { parameter, argument in
            module.arena.exprType(argument).map { (parameter.type, $0) }
        }
        guard !typePairs.isEmpty else { return nil }
        var substitution = requireLeanResult(LeanParser.inlineTypeSubstitutions(
            typePairs,
            types: sema.types,
            typeVarBySymbol: typeVarBySymbol,
            variableCount: signature.typeParameterSymbols.count
        ))
        // Argument matching alone can infer the callback's narrower result
        // for R (e.g. Int), ignoring the alternative value of type C : R.
        // At a typed call, the result already reflects the resolved common
        // type. Keep that representation for the inline body's merge slots.
        if let resultType,
           case let .typeParam(result) = sema.types.kind(of: signature.returnType),
           result.nullability == .nonNull, result.capture == nil,
           let resultVar = typeVarBySymbol[result.symbol],
           signature.typeParameterSymbols.contains(where: { parameter in
               sema.symbols.typeParameterUpperBounds(for: parameter).contains { bound in
                   if case let .typeParam(target) = sema.types.kind(of: bound) {
                       return target.symbol == result.symbol
                   }
                   return false
               }
           })
        {
            substitution[resultVar] = resultType
        }
        guard !substitution.isEmpty else {
            return nil
        }
        return InlineTypeSubstitution(
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    func applying(to type: TypeID?, in ctx: KIRContext) -> TypeID? {
        guard let type, let sema = ctx.sema else {
            return type
        }
        return sema.types.substituteTypeParameters(
            in: type,
            substitution: substitution,
            typeVarBySymbol: typeVarBySymbol
        )
    }

    var soleSubstitutedType: TypeID? {
        guard substitution.count == 1 else {
            return nil
        }
        return substitution.values.first
    }
}

enum InlineReifiedTypeTokens {
    static func buildTypeParamTokenValues(
        inlineTarget: KIRFunction,
        parameterValues: [SymbolID: KIRExprID],
        ctx: KIRContext
    ) -> [SymbolID: KIRExprID] {
        guard let sema = ctx.sema,
              let sig = sema.symbols.functionSignature(for: inlineTarget.symbol),
              !sig.reifiedTypeParameterIndices.isEmpty
        else {
            return [:]
        }
        var result: [SymbolID: KIRExprID] = [:]
        for index in sig.reifiedTypeParameterIndices.sorted() {
            guard index < sig.typeParameterSymbols.count else { continue }
            let typeParamSymbol = sig.typeParameterSymbols[index]
            let tokenSymbol = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParamSymbol)
            if let tokenArg = parameterValues[tokenSymbol] {
                result[typeParamSymbol] = tokenArg
            }
        }
        return result
    }
}
