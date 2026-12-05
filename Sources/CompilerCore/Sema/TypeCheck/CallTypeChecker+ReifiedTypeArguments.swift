extension CallTypeChecker {
    func validateReifiedTypeArguments(
        for callee: SymbolID,
        substitutedTypeArguments: [TypeVarID: TypeID],
        range: SourceRange,
        sema: SemaModule
    ) -> Bool {
        guard let signature = sema.symbols.functionSignature(for: callee) else { return true }
        let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let isKotlinArrayOf = sema.symbols.symbol(callee)?.fqName == ["kotlin", "arrayOf"].map(driver.interner.intern)
        guard !signature.reifiedTypeParameterIndices.isEmpty || isKotlinArrayOf else { return true }

        let arguments = signature.typeParameterSymbols.map { parameter in
            typeVarBySymbol[parameter].flatMap { substitutedTypeArguments[$0] }
        }
        var facts: [UInt64] = []
        facts.reserveCapacity(arguments.count * 6)
        for (index, argument) in arguments.enumerated() {
            facts.append(signature.reifiedTypeParameterIndices.contains(index) ? 1 : 0)
            facts.append(contentsOf: reifiedArgumentFacts(for: argument, types: sema.types))
        }

        let plan = requireLeanResult(LeanParser.runScan(ReifiedCallArgumentsInput(
            parameterFacts: facts,
            isKotlinArrayOf: isKotlinArrayOf
        ))).words
        precondition(plan.count == arguments.count, "Invalid Lean reified argument plan")
        var hasInvalidArgument = false
        for (index, diagnostic) in plan.enumerated() where diagnostic != 0 {
            guard let argument = arguments[index] else {
                preconditionFailure("Lean diagnosed a missing reified argument")
            }
            let message: String
            switch diagnostic {
            case 1:
                message = "Cannot use '\(reifiedCapturedArgumentName(of: argument, sema: sema))' as reified type parameter."
            case 2:
                guard case let .intersection(parts) = sema.types.kind(of: argument) else {
                    preconditionFailure("Lean diagnosed an intersection for a non-intersection type")
                }
                let parameter = signature.typeParameterSymbols[index]
                let name = sema.symbols.symbol(parameter).map { driver.interner.resolve($0.name) } ?? "T"
                let renderedParts = parts.map { part in
                    "'\(sema.types.displayName(of: part, symbols: sema.symbols, interner: driver.interner))'"
                }.joined(separator: " & ")
                message = "Type argument for reified type parameter '\(name)' was inferred to the intersection of [\(renderedParts)]. Reification of an intersection type results in the common supertype being used. This may lead to subtle issues and an explicit type argument is encouraged."
            default:
                preconditionFailure("Unknown Lean reified argument diagnostic")
            }
            sema.diagnostics.error("KSWIFTK-SEMA-REIFIED", message, range: range)
            hasInvalidArgument = true
        }
        return !hasInvalidArgument
    }

    private func reifiedArgumentFacts(for argument: TypeID?, types: TypeSystem) -> [UInt64] {
        guard let argument else { return [0, 0, 0, 0, 0] }
        let containsCapture: UInt64 = types.containsCapturedTypes(argument) ? 1 : 0
        guard case let .intersection(parts) = types.kind(of: argument) else {
            return [1, containsCapture, 0, 0, 0]
        }

        var anyCount: UInt64 = 0
        var uncapturedParameterCount: UInt64 = 0
        for part in parts {
            if part == types.anyType {
                anyCount += 1
            } else if case let .typeParam(parameter) = types.kind(of: part), parameter.capture == nil {
                uncapturedParameterCount += 1
            }
        }
        // Intersection size is biased by one so zero denotes a non-intersection.
        return [1, containsCapture, UInt64(parts.count) + 1, anyCount, uncapturedParameterCount]
    }

    private func reifiedCapturedArgumentName(of type: TypeID, sema: SemaModule) -> String {
        func render(_ part: TypeID) -> String {
            sema.types.displayName(of: part, symbols: sema.symbols, interner: driver.interner)
        }
        guard case let .typeParam(parameter) = sema.types.kind(of: type),
              let capture = parameter.capture
        else {
            return render(type)
        }
        if capture.lower != sema.types.nothingType {
            return "CapturedType(in \(render(capture.lower)))"
        }
        let declaredBounds = sema.types.declaredUpperBounds(for: parameter.symbol)
        let declaredBound = declaredBounds.isEmpty
            ? sema.types.nullableAnyType
            : declaredBounds.count == 1 ? declaredBounds[0] : sema.types.make(.intersection(declaredBounds))
        if capture.upper == declaredBound || capture.upper == sema.types.anyType {
            return "CapturedType(*)"
        }
        return "CapturedType(out \(render(capture.upper)))"
    }
}
