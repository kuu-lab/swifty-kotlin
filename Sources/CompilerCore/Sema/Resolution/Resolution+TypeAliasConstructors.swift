extension OverloadResolver {
    func typeAliasConstructorSignature(
        _ alias: TypeAliasConstructorContext,
        original: FunctionSignature,
        sema: SemaModule
    ) -> FunctionSignature? {
        guard case let .classType(owner) = sema.types.kind(of: alias.expandedType) else { return nil }
        let ownerArguments: [(type: TypeID?, planArgument: LeanParser.AliasConstructorOwnerArgument)] =
            owner.args.map { argument in
                switch argument {
                case let .invariant(type), let .out(type), let .in(type):
                    if case let .typeParam(parameter) = sema.types.kind(of: type) {
                        return (type, .parameter(parameter.symbol))
                    }
                    return (type, .concrete)
                case .star:
                    return (nil, .star)
                }
            }
        guard let plan = LeanParser.typeAliasConstructorPlan(
            classCount: original.classTypeParameterCount,
            parameterCount: original.typeParameterSymbols.count,
            ownerArguments: ownerArguments.map(\.planArgument),
            aliasSymbols: alias.typeParameterSymbols,
            reifiedIndices: original.reifiedTypeParameterIndices
        ) else { return nil }
        let originalVariables = sema.types.makeTypeVarBySymbol(original.typeParameterSymbols)
        var ownerSubstitution: [TypeVarID: TypeID] = [:]
        for (symbol, argument) in zip(original.typeParameterSymbols, ownerArguments) {
            if let variable = originalVariables[symbol] { ownerSubstitution[variable] = argument.type }
        }
        func specialize(_ type: TypeID) -> TypeID {
            sema.types.substituteTypeParameters(
                in: type, substitution: ownerSubstitution, typeVarBySymbol: originalVariables
            )
        }
        let ownParameters = plan.constructorIndices.map { original.typeParameterSymbols[$0] }
        var bounds = Array(repeating: [TypeID](), count: alias.typeParameterSymbols.count)
        for (index, target) in plan.aliasBoundTargets.enumerated() {
            guard let aliasIndex = target else { continue }
            let symbol = original.typeParameterSymbols[index]
            let declaredBounds = (original.typeParameterUpperBoundsList.indices.contains(index)
                ? original.typeParameterUpperBoundsList[index] : [])
                + sema.symbols.typeParameterUpperBounds(for: symbol)
            for bound in declaredBounds.map(specialize) where !bounds[aliasIndex].contains(bound) {
                bounds[aliasIndex].append(bound)
            }
        }
        for index in plan.constructorIndices {
            bounds.append(original.typeParameterUpperBoundsList.indices.contains(index)
                ? original.typeParameterUpperBoundsList[index].map(specialize) : [])
        }
        return FunctionSignature(
            receiverType: original.receiverType.map(specialize),
            contextReceiverTypes: original.contextReceiverTypes.map(specialize),
            parameterTypes: original.parameterTypes.map(specialize),
            returnType: alias.resultType ?? alias.expandedType,
            isSuspend: original.isSuspend,
            canThrow: original.canThrow,
            valueParameterSymbols: original.valueParameterSymbols,
            valueParameterHasDefaultValues: original.valueParameterHasDefaultValues,
            valueParameterIsVararg: original.valueParameterIsVararg,
            valueParameterAllowsNonLocalReturn: original.valueParameterAllowsNonLocalReturn,
            hasExplicitInlineParameterMetadata: original.hasExplicitInlineParameterMetadata,
            typeParameterSymbols: alias.typeParameterSymbols + ownParameters,
            reifiedTypeParameterIndices: plan.reifiedIndices,
            typeParameterUpperBoundsList: bounds,
            classTypeParameterCount: alias.typeParameterSymbols.count
        )
    }

    func typeAliasConstructorBindingArguments(
        _ alias: TypeAliasConstructorContext,
        original: FunctionSignature,
        specialized: FunctionSignature,
        substitution: [TypeVarID: TypeID],
        types: TypeSystem
    ) -> [TypeVarID: TypeID] {
        let variables = types.makeTypeVarBySymbol(specialized.typeParameterSymbols)
        guard !original.typeParameterSymbols.isEmpty else { return [:] }
        let originalVariables = types.makeTypeVarBySymbol(original.typeParameterSymbols)
        let ownerArguments: [TypeID?]
        if case let .classType(owner) = types.kind(of: alias.expandedType) {
            ownerArguments = owner.args.map { argument in
                switch argument {
                case let .invariant(type), let .out(type), let .in(type): type
                case .star: nil
                }
            }
        } else {
            ownerArguments = []
        }
        let plan = LeanParser.typeAliasConstructorBindingPlan(
            ownerArguments: ownerArguments,
            originalSymbols: original.typeParameterSymbols,
            specializedSymbols: specialized.typeParameterSymbols,
            classCount: original.classTypeParameterCount
        )
        var result: [TypeVarID: TypeID] = [:]
        for (destination, source) in plan {
            let symbol = original.typeParameterSymbols[destination]
            guard let variable = originalVariables[symbol] else { continue }
            switch source {
            case let .owner(index):
                if let type = ownerArguments[index] {
                    result[variable] = types.substituteTypeParameters(
                        in: type, substitution: substitution, typeVarBySymbol: variables
                    )
                }
            case let .specialized(variableInAlias):
                if let type = substitution[variableInAlias] {
                    result[variable] = type
                }
            }
        }
        return result
    }
}
