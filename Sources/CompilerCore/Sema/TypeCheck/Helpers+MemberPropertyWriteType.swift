extension TypeCheckHelpers {
    private typealias WriteApproximation = LeanMemberWriteApproximation

    private struct PropertyBounds {
        let lower: TypeID
        let upper: TypeID

        subscript(bound: WriteApproximation.Bound) -> TypeID {
            switch bound {
            case .lower: lower
            case .upper: upper
            }
        }
    }

    private enum InvariantApproximation {
        case argument(TypeArg)
        case type(TypeID)
    }

    func memberPropertyWriteType(
        symbol: SymbolID, receiverType: TypeID, fallback: TypeID, sema: SemaModule
    ) -> TypeID {
        guard let owner = sema.symbols.parentSymbol(for: symbol),
              let declaredType = sema.symbols.jvmJavaFieldWriteTypes[symbol] ?? sema.symbols.propertyType(for: symbol),
              let receiver = propertyReceiverClassType(receiverType, owner: owner, sema: sema)
        else { return fallback }
        return approximateMemberPropertyType(
            declaredType, receiver: receiver, owner: owner, bound: .lower, sema: sema
        ) ?? fallback
    }

    func contravariantMemberPropertyReadType(
        _ declaredType: TypeID, receiverType: TypeID, owner: SymbolID, sema: SemaModule
    ) -> TypeID? {
        guard let receiver = propertyReceiverClassType(receiverType, owner: owner, sema: sema),
              receiver.args.contains(where: { if case .in = $0 { true } else { false } })
        else { return nil }
        return approximateMemberPropertyType(
            declaredType, receiver: receiver, owner: owner, bound: .upper, sema: sema
        )
    }

    private func approximateMemberPropertyType(
        _ declaredType: TypeID, receiver: ClassType, owner: SymbolID,
        bound: WriteApproximation.Bound, sema: SemaModule
    ) -> TypeID? {
        let parameters = sema.types.nominalTypeParameterSymbols(for: receiver.classSymbol)
        let symbolicArguments = parameters.map {
            TypeArg.invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
        }
        guard let ownerArguments = sema.types.liftedNominalSupertypeArgs(
            from: receiver.classSymbol, childArgs: symbolicArguments, to: owner
        ) else { return nil }
        let ownerParameters = sema.types.nominalTypeParameterSymbols(for: owner)
        let ownerVariables = sema.types.makeTypeVarBySymbol(ownerParameters)
        var ownerSubstitution: [TypeVarID: TypeID] = [:]
        for (parameter, argument) in zip(ownerParameters, ownerArguments) {
            guard let variable = ownerVariables[parameter] else { continue }
            switch argument {
            case let .invariant(type), let .in(type), let .out(type): ownerSubstitution[variable] = type
            case .star: ownerSubstitution[variable] = sema.types.nullableAnyType
            }
        }
        let symbolicType = sema.types.substituteTypeParameters(
            in: declaredType, substitution: ownerSubstitution, typeVarBySymbol: ownerVariables
        )
        let nominalBounds = sema.types.nominalTypeParameterUpperBounds(for: receiver.classSymbol)
        var bounds: [SymbolID: PropertyBounds] = [:]
        for (index, pair) in zip(parameters, receiver.args).enumerated() {
            let (parameter, argument) = pair
            let declaredBounds = nominalBounds.flatMap { $0.indices.contains(index) ? $0[index] : nil }
                ?? sema.symbols.typeParameterUpperBounds(for: parameter)
            let upperBound = declaredBounds.isEmpty ? sema.types.nullableAnyType : sema.types.make(.intersection(declaredBounds))
            func resolve(_ source: WriteApproximation.BoundSource) -> TypeID {
                switch source {
                case .declared: return upperBound
                case .nothing: return sema.types.nothingType
                case .argument:
                    switch argument {
                    case let .invariant(type), let .in(type), let .out(type): return type
                    case .star: preconditionFailure("A star projection has no argument type")
                    }
                }
            }
            let (lower, upper) = WriteApproximation.receiverBounds(for: argument)
            bounds[parameter] = PropertyBounds(lower: resolve(lower), upper: resolve(upper))
        }
        return approximatePropertyType(symbolicType, bound: bound, bounds: bounds, types: sema.types)
    }

    private func propertyReceiverClassType(_ type: TypeID, owner: SymbolID, sema: SemaModule) -> ClassType? {
        var pending = [type]
        var visited: Set<TypeID> = []
        while let current = pending.popLast() {
            guard visited.insert(current).inserted else { continue }
            switch sema.types.kind(of: sema.types.makeNonNullable(current)) {
            case let .classType(nominal):
                if sema.types.isNominalSubtypeSymbol(nominal.classSymbol, of: owner) { return nominal }
            case let .typeParam(parameter):
                pending.append(contentsOf: sema.symbols.typeParameterUpperBounds(for: parameter.symbol).reversed())
            case let .intersection(parts): pending.append(contentsOf: parts.reversed())
            default: break
            }
        }
        return nil
    }

    private func approximatePropertyType(
        _ type: TypeID, bound: WriteApproximation.Bound,
        bounds: [SymbolID: PropertyBounds], types: TypeSystem, activeTypes: Set<TypeID> = []
    ) -> TypeID {
        guard !activeTypes.contains(type) else {
            switch WriteApproximation.resolveCycle(bound: bound) {
            case .nothing: return types.nothingType
            case .nullableAny: return types.nullableAnyType
            }
        }
        let activeTypes = activeTypes.union([type])
        func approximate(_ type: TypeID, at bound: WriteApproximation.Bound) -> TypeID {
            approximatePropertyType(type, bound: bound, bounds: bounds, types: types, activeTypes: activeTypes)
        }
        func approximateInvariant(_ type: TypeID, nullability: Nullability, canProject: Bool) -> InvariantApproximation {
            let low = approximate(type, at: .lower)
            let high = approximate(type, at: .upper)
            switch WriteApproximation.resolveInvariant(bound: bound, low: low, high: high, canProject: canProject, types: types) {
            case .exact: return .argument(.invariant(low))
            case .out: return .argument(.out(high))
            case .in: return .argument(.in(low))
            case .nothing: return .type(types.withNullability(nullability, for: types.nothingType))
            case .nullableAny: return .type(types.nullableAnyType)
            }
        }

        switch types.kind(of: type) {
        case let .typeParam(parameter):
            guard let bounds = bounds[parameter.symbol] else { return type }
            let result = bounds[bound]
            let resolved = result == type ? result : approximate(result, at: bound)
            return parameter.nullability == .nonNull ? resolved : types.withNullability(parameter.nullability, for: resolved)
        case let .functionType(function):
            let inputBound = bound.functionInput
            return types.make(.functionType(FunctionType(
                contextReceivers: function.contextReceivers.map { approximate($0, at: inputBound) },
                receiver: function.receiver.map { approximate($0, at: inputBound) },
                params: function.params.map { approximate($0, at: inputBound) },
                returnType: approximate(function.returnType, at: bound),
                isSuspend: function.isSuspend, isCallableReference: function.isCallableReference,
                nullability: function.nullability, throws: function.throws
            )))
        case let .classType(nominal):
            let variances = types.nominalTypeParameterVariances(for: nominal.classSymbol)
            var arguments: [TypeArg] = []
            arguments.reserveCapacity(nominal.args.count)
            for (index, argument) in nominal.args.enumerated() {
                let variance = index < variances.count ? variances[index] : .invariant
                switch WriteApproximation.argumentPlan(argument, declaration: variance, bound: bound) {
                case .lower: arguments.append(argument.mapTypes { approximate($0, at: .lower) })
                case .upper: arguments.append(argument.mapTypes { approximate($0, at: .upper) })
                case .keep: arguments.append(argument)
                case .compareBounds:
                    guard case let .invariant(inner) = argument else {
                        preconditionFailure("Only an invariant projection can compare bounds")
                    }
                    switch approximateInvariant(inner, nullability: nominal.nullability, canProject: true) {
                    case let .argument(projected): arguments.append(projected)
                    case let .type(type): return type
                    }
                }
            }
            return types.make(.classType(ClassType(
                classSymbol: nominal.classSymbol,
                args: arguments,
                enclosingTypeArgs: nominal.enclosingTypeArgs,
                nullability: nominal.nullability
            )))
        case let .intersection(parts):
            return types.make(.intersection(parts.map { approximate($0, at: bound) }))
        case let .kClassType(kClass):
            let symbol = types.kClassInterfaceSymbol
            switch approximateInvariant(kClass.argument, nullability: kClass.nullability, canProject: symbol != nil) {
            case let .type(type):
                return type
            case let .argument(.invariant(argument)):
                return types.makeKClassType(argument: argument, nullability: kClass.nullability)
            case let .argument(projected):
                guard let symbol else { preconditionFailure("A KClass projection requires the KClass interface") }
                return types.make(.classType(ClassType(
                    classSymbol: symbol, args: [projected], nullability: kClass.nullability
                )))
            }
        default:
            return type
        }
    }
}
