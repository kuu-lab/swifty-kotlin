extension OverloadResolver {
    func satisfiesOnlyInputTypes(
        signature: FunctionSignature,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        inputConstraints: [VariableConstraint],
        ctx: SemaModule
    ) -> Bool {
        let required: [(variable: TypeVarID, inferred: TypeID)] = signature.typeParameterSymbols.compactMap { symbol in
            guard ctx.symbols.annotations(for: symbol).contains(where: {
                $0.annotationFQName == KnownCompilerAnnotation.onlyInputTypes.qualifiedName
            }),
                let variable = typeVarBySymbol[symbol],
                let inferred = substitution[variable]
            else { return nil }
            return (variable, inferred)
        }
        guard !required.isEmpty else { return true }
        return requireLeanResult(LeanParser.satisfiesOnlyInputTypes(
            required: required,
            inputConstraints: inputConstraints
        ))
    }

    func checkForUninferredTypeVariables(
        signature: FunctionSignature,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        range: SourceRange,
        typeSystem: TypeSystem,
        deferredVariables: Set<TypeVarID> = []
    ) -> Diagnostic? {
        for typeParamSymbol in signature.typeParameterSymbols {
            guard let typeVar = typeVarBySymbol[typeParamSymbol],
                  !deferredVariables.contains(typeVar)
            else {
                continue
            }
            let resolved = substitution[typeVar]
            guard resolved == nil || resolved == typeSystem.errorType else {
                continue
            }
            // Every declared type parameter must be inferable for the
            // candidate to be applicable — kotlinc rejects even parameters
            // that appear in neither the parameter nor the return type
            // (`fun <T, U> foo(x: T): T` cannot infer `U`, and
            // `fun <T> f(d: D? = null)` loses to a non-generic overload
            // because `T` is uninferable; KUU-4466).
            return Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-INFER",
                message: "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type.",
                primaryRange: range,
                secondaryRanges: []
            )
        }
        return nil
    }

    // A reified T::class has type KClass<T> even when T may be nullable.
    // Keep T itself for type inference and runtime tokens. Only KClass's own
    // dispatch parameter gets this exception, never a generic extension's T.
    func reifiedKClassReceiverArgument(
        _ receiver: TypeID?, owner: SymbolID?, ctx: SemaModule
    ) -> TypeID? {
        guard let owner, owner == ctx.types.kClassInterfaceSymbol, let receiver else { return nil }
        let nominal = ctx.types.nominalKClassReceiverType(receiver) ?? receiver
        guard case let .classType(reference) = ctx.types.kind(of: nominal),
              reference.classSymbol == owner,
              case let .invariant(argument)? = reference.args.first,
              case let .typeParam(parameter) = ctx.types.kind(of: argument),
              parameter.capture == nil, parameter.nullability == .nonNull,
              ctx.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true
        else { return nil }
        return argument
    }

    func checkTypeParameterBounds(
        signature: FunctionSignature,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID],
        starProjectedReceiverParameters: Set<SymbolID> = [],
        reifiedKClassArgument: TypeID? = nil,
        range: SourceRange,
        ctx: SemaModule
    ) -> Diagnostic? {
        guard !ctx.jvmClasspathStubFiles.contains(range.start.file) else { return nil }

        func mergedUpperBounds(signatureBounds: [TypeID], symbolBounds: [TypeID]) -> [TypeID] {
            var merged: [TypeID] = []
            merged.reserveCapacity(signatureBounds.count + symbolBounds.count)
            var seen = Set<TypeID>()
            for bound in signatureBounds where seen.insert(bound).inserted {
                merged.append(bound)
            }
            for bound in symbolBounds where seen.insert(bound).inserted {
                merged.append(bound)
            }
            return merged
        }

        for (index, typeParamSymbol) in signature.typeParameterSymbols.enumerated() {
            // A read-only receiver's star denotes an existential type constrained by its declaration.
            // Its readable approximation cannot be rechecked as a concrete F-bounded type argument.
            if starProjectedReceiverParameters.contains(typeParamSymbol) { continue }
            let signatureUpperBounds = signature.upperBounds(at: index)
            let symbolUpperBounds = ctx.symbols.typeParameterUpperBounds(for: typeParamSymbol)
            let upperBounds = mergedUpperBounds(
                signatureBounds: signatureUpperBounds,
                symbolBounds: symbolUpperBounds
            )

            guard let typeVar = typeVarBySymbol[typeParamSymbol],
                  let substitutedType = substitution[typeVar]
            else {
                continue
            }

            for bound in upperBounds {
                let substitutedBound = ctx.types.substituteTypeParameters(
                    in: bound,
                    substitution: substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
                if index == 0, signature.classTypeParameterCount == 1,
                   substitutedType == reifiedKClassArgument, substitutedBound == ctx.types.anyType {
                    continue
                }
                if !ctx.types.isSubtype(substitutedType, substitutedBound),
                   !ctx.diagnostics.isSuppressed(code: "KSWIFTK-SEMA-BOUND", range: range)
                {
                    return Diagnostic(
                        severity: .error,
                        code: "KSWIFTK-SEMA-BOUND",
                        message: "Type argument does not satisfy upper bound constraint.",
                        primaryRange: range,
                        secondaryRanges: []
                    )
                }
            }
        }
        return nil
    }
}
