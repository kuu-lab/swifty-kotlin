private func typeArgInnerType(_ arg: TypeArg) -> TypeID? {
    switch arg {
    case let .invariant(type), let .out(type), let .in(type):
        return type
    case .star:
        return nil
    }
}

private func starProjectionUpperBound(for type: TypeID, typeSystem: TypeSystem) -> TypeID {
    guard case let .typeParam(typeParam) = typeSystem.kind(of: type) else {
        return typeSystem.nullableAnyType
    }
    let upperBounds = typeSystem.declaredUpperBounds(for: typeParam.symbol)
    guard !upperBounds.isEmpty else {
        return typeSystem.nullableAnyType
    }
    return typeSystem.glb(upperBounds)
}

/// The upper bound a star projection at `argumentIndex` carries from the
/// projected nominal's own declaration (`Box<*> == Box<out Bound>`).
/// Imported signatures can carry type-parameter symbols whose declared bounds
/// never reach the symbol table, so the bound must come from the nominal —
/// not from the candidate signature's type parameter.
private func declaredStarProjectionUpperBound(
    classSymbol: SymbolID,
    argumentIndex: Int,
    typeSystem: TypeSystem
) -> TypeID? {
    let parameters = typeSystem.allTypeParameterSymbols(for: classSymbol)
    guard parameters.indices.contains(argumentIndex) else { return nil }
    let bounds = typeSystem.declaredUpperBounds(for: parameters[argumentIndex])
    return bounds.isEmpty ? nil : typeSystem.glb(bounds)
}

private func comparableArgument(of subtype: TypeID, typeSystem: TypeSystem) -> TypeID? {
    let nonNullSubtype = typeSystem.makeNonNullable(subtype)
    switch typeSystem.kind(of: nonNullSubtype) {
    case .primitive, .stringStruct:
        return nonNullSubtype
    case let .classType(classType):
        guard let comparableSymbol = typeSystem.comparableInterfaceSymbol,
              let supertypeArgs = typeSystem.liftedNominalSupertypeArgs(
                  from: classType,
                  to: comparableSymbol
              ),
              let comparableArg = supertypeArgs.first
        else {
            return nil
        }
        return typeArgInnerType(comparableArg)
    case let .typeParam(typeParam):
        guard let symbolTable = typeSystem.symbolTable,
              let comparableSymbol = typeSystem.comparableInterfaceSymbol
        else {
            return nil
        }
        for upperBound in symbolTable.typeParameterUpperBounds(for: typeParam.symbol) {
            guard case let .classType(boundClass) = typeSystem.kind(of: upperBound),
                  boundClass.classSymbol == comparableSymbol,
                  let comparableArg = boundClass.args.first,
                  let argument = typeArgInnerType(comparableArg)
            else {
                continue
            }
            return argument
        }
        return nil
    case let .intersection(parts):
        for part in parts {
            if let argument = comparableArgument(of: part, typeSystem: typeSystem) {
                return argument
            }
        }
        return nil
    default:
        return nil
    }
}

struct CallArgumentMappings {
    let parameterMapping: [Int: Int]
    let contextParameterArgumentMapping: [Int: Int]
}

enum CallArgumentMappingResult {
    case success(CallArgumentMappings)
    case missingParameterValue(InternedString?)
    case failure
}

extension OverloadResolver {
    /// Drives the Lean argument-mapping scan: pre-resolves label→parameter
    /// and label→context indices, callable oracle bits, and flag words, then
    /// replays the outcome into the existing result type.  Returns nil when the
    /// Lean runtime is unavailable so the caller falls back to the original
    /// implementation.
    private func leanBuildArgumentMappings(
        signature: FunctionSignature,
        callArgs: [CallArg],
        symbols: SymbolTable,
        typeSystem: TypeSystem,
        inheritedDefaultValues: [Bool]?,
        isCallableArgument: ((Int) -> Bool)?
    ) -> CallArgumentMappingResult? {
        let paramCount = signature.parameterTypes.count
        guard paramCount <= 512, callArgs.count <= 512 else { return nil }
        let hasDefaults = Self.normalizeFlags(inheritedDefaultValues ?? signature.valueParameterHasDefaultValues, count: paramCount)
        let isVararg = Self.normalizeFlags(signature.valueParameterIsVararg, count: paramCount)
        let names = parameterNames(for: signature, symbols: symbols, count: paramCount)
        func callableLike(_ type: TypeID) -> Bool {
            if case .functionType = typeSystem.kind(of: type) { return true }
            return false
        }
        var input: [UInt64] = [UInt64(paramCount), UInt64(callArgs.count)]
        for flag in isVararg { input.append(flag ? 1 : 0) }
        for flag in hasDefaults { input.append(flag ? 1 : 0) }
        for index in 0 ..< paramCount {
            input.append(callableLike(signature.parameterTypes[index]) ? 1 : 0)
        }
        for (argIndex, arg) in callArgs.enumerated() {
            var flags: UInt64 = 0
            var valueRes: UInt64 = 0
            var ctxRes: UInt64 = 0
            if let label = arg.label {
                flags |= 1
                if let pi = names.firstIndex(where: { $0 == label }) {
                    valueRes = UInt64(pi + 1)
                }
                if let ci = signature.contextParameterSymbols.firstIndex(where: { symbol in
                    guard let name = symbols.symbol(symbol)?.name else { return false }
                    return name != .invalid && name == label
                }) {
                    ctxRes = UInt64(ci + 1)
                }
            }
            if arg.isSpread { flags |= 2 }
            if arg.isTrailingLambda == true { flags |= 4 }
            if arg.isTrailingLambda != nil { flags |= 8 }
            if arg.bindsToLastParameter { flags |= 16 }
            let callable = isCallableArgument?(argIndex) ?? callableLike(arg.type)
            if callable { flags |= 32 }
            input.append(flags)
            input.append(valueRes)
            input.append(ctxRes)
        }
        guard let outcome = LeanParser.argumentMapping(input) else { return nil }
        switch outcome.status {
        case 0:
            return .failure
        case 1:
            let idx = outcome.missingPlusOne
            if idx >= 1, idx <= names.count {
                return .missingParameterValue(names[idx - 1])
            }
            return .missingParameterValue(nil)
        case 2:
            var parameterMapping: [Int: Int] = [:]
            for pair in outcome.valueMapping {
                parameterMapping[pair.arg] = pair.param
            }
            var contextMapping: [Int: Int] = [:]
            for pair in outcome.contextMapping {
                contextMapping[pair.arg] = pair.param
            }
            return .success(CallArgumentMappings(
                parameterMapping: parameterMapping,
                contextParameterArgumentMapping: contextMapping
            ))
        default:
            return nil
        }
    }

    func buildArgumentMappings(
        signature: FunctionSignature,
        callArgs: [CallArg],
        symbols: SymbolTable,
        typeSystem: TypeSystem,
        inheritedDefaultValues: [Bool]? = nil,
        isCallableArgument: ((Int) -> Bool)? = nil
    ) -> CallArgumentMappingResult {
        guard signature.hasStableParameterNames || !callArgs.contains(where: { $0.label != nil }) else {
            return .failure
        }
        if let lean = leanBuildArgumentMappings(
            signature: signature,
            callArgs: callArgs,
            symbols: symbols,
            typeSystem: typeSystem,
            inheritedDefaultValues: inheritedDefaultValues,
            isCallableArgument: isCallableArgument
        ) {
            return lean
        }
        var contextParameterArgumentMapping: [Int: Int] = [:]
        for (argumentIndex, argument) in callArgs.enumerated() {
            guard let label = argument.label,
                  let contextIndex = signature.contextParameterSymbols.firstIndex(where: { symbol in
                      guard let name = symbols.symbol(symbol)?.name else { return false }
                      return name != .invalid && name == label
                  })
            else {
                continue
            }
            guard !argument.isSpread,
                  argument.isTrailingLambda != true,
                  !contextParameterArgumentMapping.values.contains(contextIndex)
            else {
                return .failure
            }
            contextParameterArgumentMapping[argumentIndex] = contextIndex
        }

        let explicitContextArgumentIndices = Set(contextParameterArgumentMapping.keys)
        if let lastExplicitContextArgument = explicitContextArgumentIndices.max(),
           callArgs.indices.contains(where: { index in
               index > lastExplicitContextArgument
                   && !explicitContextArgumentIndices.contains(index)
                   && callArgs[index].label == nil
           })
        {
            // KEEP-448 disallows positional arguments after an explicit context
            // argument because context parameters have no positional slot.
            return .failure
        }

        let valueArgumentIndices = callArgs.indices.filter { !explicitContextArgumentIndices.contains($0) }
        let valueArguments = valueArgumentIndices.map { callArgs[$0] }
        let compactCallableArgument: ((Int) -> Bool)? = isCallableArgument.map { isCallable in
            { compactIndex in isCallable(valueArgumentIndices[compactIndex]) }
        }
        let compactValueMapping: [Int: Int]
        switch buildValueParameterMapping(
            signature: signature,
            callArgs: valueArguments,
            symbols: symbols,
            typeSystem: typeSystem,
            inheritedDefaultValues: inheritedDefaultValues,
            isCallableArgument: compactCallableArgument
        ) {
        case let .success(mapping):
            compactValueMapping = mapping
        case let .missingParameterValue(name):
            return .missingParameterValue(name)
        case .failure:
            return .failure
        }
        var parameterMapping: [Int: Int] = [:]
        for (compactIndex, parameterIndex) in compactValueMapping {
            parameterMapping[valueArgumentIndices[compactIndex]] = parameterIndex
        }
        return .success(CallArgumentMappings(
            parameterMapping: parameterMapping,
            contextParameterArgumentMapping: contextParameterArgumentMapping
        ))
    }

    func explicitContextParameterArgumentMapping(
        signature: FunctionSignature,
        argumentLabels: [InternedString?],
        symbols: SymbolTable
    ) -> [Int: Int]? {
        var mapping: [Int: Int] = [:]
        for (argumentIndex, label) in argumentLabels.enumerated() {
            guard let label,
                  let contextIndex = signature.contextParameterSymbols.firstIndex(where: { symbol in
                      guard let name = symbols.symbol(symbol)?.name else { return false }
                      return name != .invalid && name == label
                  })
            else {
                continue
            }
            guard !mapping.values.contains(contextIndex) else { return nil }
            mapping[argumentIndex] = contextIndex
        }
        return mapping
    }

    func buildParameterMapping(
        signature: FunctionSignature,
        callArgs: [CallArg],
        symbols: SymbolTable,
        typeSystem: TypeSystem,
        inheritedDefaultValues: [Bool]? = nil,
        isCallableArgument: ((Int) -> Bool)? = nil
    ) -> [Int: Int]? {
        guard case let .success(mappings) = buildArgumentMappings(
            signature: signature,
            callArgs: callArgs,
            symbols: symbols,
            typeSystem: typeSystem,
            inheritedDefaultValues: inheritedDefaultValues,
            isCallableArgument: isCallableArgument
        ) else {
            return nil
        }
        return mappings.parameterMapping
    }

    private enum ValueParameterMappingResult {
        case success([Int: Int])
        case missingParameterValue(InternedString?)
        case failure
    }

    private func buildValueParameterMapping(
        signature: FunctionSignature,
        callArgs: [CallArg],
        symbols: SymbolTable,
        typeSystem: TypeSystem,
        inheritedDefaultValues: [Bool]? = nil,
        isCallableArgument: ((Int) -> Bool)? = nil
    ) -> ValueParameterMappingResult {
        let paramCount = signature.parameterTypes.count
        if paramCount == 0 {
            return callArgs.isEmpty ? .success([:]) : .failure
        }

        let hasDefaultValues = Self.normalizeFlags(inheritedDefaultValues ?? signature.valueParameterHasDefaultValues, count: paramCount)
        let isVararg = Self.normalizeFlags(signature.valueParameterIsVararg, count: paramCount)
        let paramNames = parameterNames(
            for: signature,
            symbols: symbols,
            count: paramCount
        )
        func isCallableLike(_ type: TypeID) -> Bool {
            if case .functionType = typeSystem.kind(of: type) {
                return true
            }
            return false
        }
        func trailingLambdaParameterIndex(for argIndex: Int) -> Int? {
            guard argIndex == callArgs.count - 1 else {
                return nil
            }
            if let isTrailing = callArgs[argIndex].isTrailingLambda {
                let lastParameter = paramCount - 1
                guard isTrailing, !isVararg[lastParameter],
                      !boundNonVarargParams.contains(lastParameter)
                else { return nil }
                return lastParameter
            }
            let argumentIsCallable = isCallableArgument?(argIndex) ?? isCallableLike(callArgs[argIndex].type)
            guard argumentIsCallable else { return nil }
            let remainingIndices = positionalCursor..<paramCount
            for paramIndex in remainingIndices.reversed() {
                guard isCallableLike(signature.parameterTypes[paramIndex]) else {
                    continue
                }
                if isVararg[paramIndex] || boundNonVarargParams.contains(paramIndex) {
                    continue
                }
                var satisfiesTrailingRequirements = true
                if paramIndex + 1 < paramCount {
                    for index in (paramIndex + 1)..<paramCount {
                        if isVararg[index] || boundNonVarargParams.contains(index) || hasDefaultValues[index] {
                            continue
                        }
                        satisfiesTrailingRequirements = false
                        break
                    }
                }
                if satisfiesTrailingRequirements {
                    return paramIndex
                }
            }
            return nil
        }
        func trailingRequiredParameterCount(after paramIndex: Int) -> Int {
            guard paramIndex + 1 < paramCount else {
                return 0
            }
            var count = 0
            for index in (paramIndex + 1)..<paramCount {
                if isVararg[index] {
                    continue
                }
                if boundNonVarargParams.contains(index) {
                    continue
                }
                if hasDefaultValues[index] {
                    continue
                }
                count += 1
            }
            return count
        }
        func advancePositionalCursor(for argIndex: Int) {
            while positionalCursor < paramCount {
                if !isVararg[positionalCursor], boundNonVarargParams.contains(positionalCursor) {
                    positionalCursor += 1
                    continue
                }
                if isVararg[positionalCursor] {
                    if boundNamedVarargParams.contains(positionalCursor) {
                        positionalCursor += 1
                        continue
                    }
                    if callArgs[argIndex].isTrailingLambda != nil { break }
                    let trailingRequiredCount = trailingRequiredParameterCount(after: positionalCursor)
                    if callArgs.count - argIndex <= trailingRequiredCount {
                        positionalCursor += 1
                        continue
                    }
                }
                break
            }
        }
        var mapping: [Int: Int] = [:]
        var boundNonVarargParams: Set<Int> = []
        var boundNamedVarargParams: Set<Int> = []
        var sawNamedArgument = false
        var sawOutOfOrderNamedArgument = false
        var positionalCursor = 0
        // Highest parameter index bound so far by any argument (named or
        // positional). Kotlin only allows a positional argument after a named
        // one when the parameter order still matches declaration order; a
        // vararg parameter that is declared *before* an already-bound named
        // parameter (e.g. `fun f(vararg items: Int, name: String)` called as
        // `f(name = "x", 1, 2)`) would otherwise be silently accepted here.
        var maxBoundParamIndex = -1

        for (argIndex, arg) in callArgs.enumerated() {
            if arg.bindsToLastParameter {
                let parameterIndex = paramCount - 1
                guard argIndex == callArgs.count - 1,
                      arg.label == nil,
                      !arg.isSpread,
                      arg.isTrailingLambda != true,
                      !mapping.values.contains(parameterIndex)
                else { return .failure }
                if !isVararg[parameterIndex] {
                    guard !boundNonVarargParams.contains(parameterIndex) else { return .failure }
                    boundNonVarargParams.insert(parameterIndex)
                }
                mapping[argIndex] = parameterIndex
                maxBoundParamIndex = max(maxBoundParamIndex, parameterIndex)
                positionalCursor = max(positionalCursor, parameterIndex + 1)
                continue
            }
            if arg.isTrailingLambda == true {
                guard arg.label == nil, !arg.isSpread,
                      let parameterIndex = trailingLambdaParameterIndex(for: argIndex)
                else { return .failure }
                boundNonVarargParams.insert(parameterIndex)
                mapping[argIndex] = parameterIndex
                maxBoundParamIndex = max(maxBoundParamIndex, parameterIndex)
                positionalCursor = max(positionalCursor, parameterIndex + 1)
                continue
            }
            if let label = arg.label {
                sawNamedArgument = true
                guard let paramIndex = paramNames.firstIndex(where: { $0 == label }) else {
                    return .failure
                }
                if paramIndex != positionalCursor {
                    sawOutOfOrderNamedArgument = true
                }
                if arg.isSpread, !isVararg[paramIndex] {
                    return .failure
                }
                if isVararg[paramIndex] {
                    guard !mapping.values.contains(paramIndex) else { return .failure }
                    boundNamedVarargParams.insert(paramIndex)
                    mapping[argIndex] = paramIndex
                    maxBoundParamIndex = max(maxBoundParamIndex, paramIndex)
                    if paramIndex == positionalCursor {
                        positionalCursor += 1
                    }
                    continue
                }
                if boundNonVarargParams.contains(paramIndex) {
                    return .failure
                }
                boundNonVarargParams.insert(paramIndex)
                mapping[argIndex] = paramIndex
                maxBoundParamIndex = max(maxBoundParamIndex, paramIndex)
                if paramIndex == positionalCursor {
                    positionalCursor += 1
                }
                continue
            }

            if sawNamedArgument {
                if let trailingLambdaParamIndex = trailingLambdaParameterIndex(for: argIndex),
                   trailingLambdaParamIndex >= maxBoundParamIndex
                {
                    if boundNonVarargParams.contains(trailingLambdaParamIndex) {
                        return .failure
                    }
                    boundNonVarargParams.insert(trailingLambdaParamIndex)
                    mapping[argIndex] = trailingLambdaParamIndex
                    maxBoundParamIndex = max(maxBoundParamIndex, trailingLambdaParamIndex)
                    if trailingLambdaParamIndex == positionalCursor {
                        positionalCursor += 1
                    }
                    continue
                }
                advancePositionalCursor(for: argIndex)
                if sawOutOfOrderNamedArgument || positionalCursor >= paramCount || positionalCursor < maxBoundParamIndex {
                    return .failure
                }
                if arg.isSpread, !isVararg[positionalCursor] {
                    return .failure
                }
                guard !boundNamedVarargParams.contains(positionalCursor) else { return .failure }
                maxBoundParamIndex = max(maxBoundParamIndex, positionalCursor)
                mapping[argIndex] = positionalCursor
                if !isVararg[positionalCursor] {
                    boundNonVarargParams.insert(positionalCursor)
                    positionalCursor += 1
                }
                continue
            }

            advancePositionalCursor(for: argIndex)
            if positionalCursor >= paramCount {
                return .failure
            }

            let paramIndex: Int
            if argIndex == callArgs.count - 1,
               let trailingIndex = trailingLambdaParameterIndex(for: argIndex) {
                paramIndex = trailingIndex
            } else {
                paramIndex = positionalCursor
            }
            if arg.isSpread, !isVararg[paramIndex] {
                return .failure
            }
            if isVararg[paramIndex] {
                guard !boundNamedVarargParams.contains(paramIndex) else { return .failure }
                mapping[argIndex] = paramIndex
                continue
            }
            boundNonVarargParams.insert(paramIndex)
            mapping[argIndex] = paramIndex
            if paramIndex == positionalCursor {
                positionalCursor += 1
            } else {
                positionalCursor = max(positionalCursor, paramIndex + 1)
            }
        }

        for paramIndex in paramNames.indices {
            if isVararg[paramIndex] {
                continue
            }
            if boundNonVarargParams.contains(paramIndex) {
                continue
            }
            if !hasDefaultValues[paramIndex] {
                return .missingParameterValue(paramNames[paramIndex])
            }
        }
        return .success(mapping)
    }

    static func normalizeFlags(_ flags: [Bool], count: Int) -> [Bool] {
        if flags.count == count {
            return flags
        }
        if flags.count > count {
            return Array(flags.prefix(count))
        }
        return flags + Array(repeating: false, count: count - flags.count)
    }

    func parameterNames(
        for signature: FunctionSignature,
        symbols: SymbolTable,
        count: Int
    ) -> [InternedString?] {
        var names: [InternedString?] = []
        names.reserveCapacity(count)
        for index in 0 ..< count {
            if index < signature.valueParameterSymbols.count,
               let symbol = symbols.symbol(signature.valueParameterSymbols[index])
            {
                names.append(symbol.name)
            } else {
                names.append(nil)
            }
        }
        return names
    }

    func usedTypeVariables(from constraints: [VariableConstraint]) -> [TypeVarID] {
        var seen: Set<TypeVarID> = []
        for constraint in constraints {
            if case let .variable(variable) = constraint.left {
                seen.insert(variable)
            }
            if case let .variable(variable) = constraint.right {
                seen.insert(variable)
            }
        }
        return seen.sorted(by: { $0.rawValue < $1.rawValue })
    }

    func containsTypeVariable(
        _ type: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem
    ) -> Bool {
        switch typeSystem.kind(of: type) {
        case let .typeParam(typeParam):
            return typeParam.capture == nil && typeVarBySymbol[typeParam.symbol] != nil
        case let .intersection(parts):
            return parts.contains {
                containsTypeVariable($0, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            }
        case let .classType(classType):
            return typeSystem.allTypeArguments(for: classType).contains { arg in
                switch arg {
                case let .invariant(inner), let .out(inner), let .in(inner):
                    containsTypeVariable(inner, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
                case .star:
                    false
                }
            }
        case let .kClassType(kClassType):
            return containsTypeVariable(kClassType.argument, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
        case let .functionType(functionType):
            if functionType.contextReceivers.contains(where: {
                containsTypeVariable($0, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            }) {
                return true
            }
            if let receiver = functionType.receiver,
               containsTypeVariable(receiver, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            {
                return true
            }
            if containsTypeVariable(functionType.returnType, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem) {
                return true
            }
            return functionType.params.contains {
                containsTypeVariable($0, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            }
        default:
            return false
        }
    }

    func decomposeSubtypeConstraint(
        subtype: TypeID,
        supertype: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem,
        blameRange: SourceRange?,
        rigidSubtypeTypeParameters: Set<SymbolID> = [],
        rigidSupertypeTypeParameters: Set<SymbolID> = []
    ) -> [VariableConstraint] {
        decomposeSubtypeConstraintImpl(
            subtype: subtype,
            supertype: supertype,
            typeVarBySymbol: typeVarBySymbol,
            typeSystem: typeSystem,
            blameRange: blameRange,
            depth: 0,
            rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
            rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
        )
    }

    private func decomposeSubtypeConstraintImpl(
        subtype: TypeID,
        supertype: TypeID,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem,
        blameRange: SourceRange?,
        depth: Int,
        rigidSubtypeTypeParameters: Set<SymbolID> = [],
        rigidSupertypeTypeParameters: Set<SymbolID> = []
    ) -> [VariableConstraint] {
        if depth > 20 {
            return [VariableConstraint(
                kind: .subtype,
                left: .type(subtype),
                right: .type(supertype),
                blameRange: blameRange
            )]
        }
        let supertypeKind = typeSystem.kind(of: supertype)
        if case let .typeParam(typeParam) = supertypeKind,
           typeParam.capture == nil,
           !rigidSupertypeTypeParameters.contains(typeParam.symbol),
           let variable = typeVarBySymbol[typeParam.symbol]
        {
            let subtypeShape: LeanSubtypeDecompositionPlanner.SubtypeShape
            var subVariable: TypeVarID?
            if case let .typeParam(subParameter) = typeSystem.kind(of: subtype),
               subParameter.capture == nil,
               !rigidSubtypeTypeParameters.contains(subParameter.symbol),
               let variable = typeVarBySymbol[subParameter.symbol],
               subParameter.nullability == .nonNull
            {
                subtypeShape = .typeParamNonNull
                subVariable = variable
            } else if case .nothing(.nullable) = typeSystem.kind(of: subtype) {
                subtypeShape = .nothingNullable
            } else {
                subtypeShape = .other
            }
            switch LeanSubtypeDecompositionPlanner.decide(
                rightIsNullable: typeParam.nullability != .nonNull,
                shape: subtypeShape
            ) {
            case .varToVar:
                guard let subVariable else {
                    return [VariableConstraint(
                        kind: .subtype,
                        left: .type(subtype),
                        right: .variable(variable),
                        blameRange: blameRange
                    )]
                }
                return [VariableConstraint(
                    kind: .subtype,
                    left: .variable(subVariable),
                    right: .variable(variable),
                    blameRange: blameRange
                )]
            case .nothingToVar:
                // `null` has type `Nothing?`. Although it is compatible
                // with every nullable `T?`, it still provides the bottom
                // type as the lower bound, so unconstrained calls such as
                // `requireNotNull(null)` infer T = Nothing.
                return [VariableConstraint(
                    kind: .subtype,
                    left: .type(typeSystem.nothingType),
                    right: .variable(variable),
                    blameRange: blameRange
                )]
            case .nonNullSubtypeToVar:
                let nonNullSubtype = typeSystem.makeNonNullable(subtype)
                return [VariableConstraint(
                    kind: .subtype,
                    left: .type(nonNullSubtype),
                    right: .variable(variable),
                    blameRange: blameRange
                )]
            case .subtypeToVar:
                return [VariableConstraint(
                    kind: .subtype,
                    left: .type(subtype),
                    right: .variable(variable),
                    blameRange: blameRange
                )]
            }
        }

        // KClass is invariant. A projected receiver determines an existential
        // T, not its readable upper bound or its writable lower bound alone.
        if case let .kClassType(receiver) = supertypeKind,
           case let .typeParam(parameter) = typeSystem.kind(of: receiver.argument),
           let variable = typeVarBySymbol[parameter.symbol],
           case let .classType(actual) = typeSystem.kind(of: subtype),
           actual.classSymbol == typeSystem.kClassInterfaceSymbol,
           actual.args.count == 1,
           typeSystem.nullabilitySubtype(actual.nullability, receiver.nullability)
        {
            let lower: TypeID
            let upper: TypeID
            let writeForbidden: Bool
            switch actual.args[0] {
            case let .in(type):
                lower = type
                upper = typeSystem.anyType
                writeForbidden = false
            case let .out(type):
                lower = typeSystem.nothingType
                upper = type
                writeForbidden = true
            case .star:
                lower = typeSystem.nothingType
                upper = typeSystem.anyType
                writeForbidden = true
            case let .invariant(type):
                return [VariableConstraint(kind: .equal, left: .variable(variable), right: .type(type), blameRange: blameRange)]
            }
            let captured = typeSystem.makeCapturedType(
                parameter: parameter.symbol,
                lower: lower,
                upper: upper,
                writeForbidden: writeForbidden
            )
            return [VariableConstraint(kind: .equal, left: .variable(variable), right: .type(captured), blameRange: blameRange)]
        }

        if case let .intersection(parts) = supertypeKind {
            var result: [VariableConstraint] = []
            for part in parts {
                result.append(contentsOf: decomposeSubtypeConstraintImpl(
                    subtype: subtype,
                    supertype: part,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                ))
            }
            if !result.isEmpty {
                return result
            }
        }

        if case let .intersection(parts) = typeSystem.kind(of: subtype),
           parts.count == 2,
           parts.contains(where: { typeSystem.kind(of: $0) == .any(.nonNull) }),
           let typeParameter = parts.compactMap({ part -> TypeParamType? in
               guard case let .typeParam(parameter) = typeSystem.kind(of: part),
                     parameter.capture == nil,
                     parameter.nullability == .nonNull
               else {
                   return nil
               }
               return parameter
           }).first,
           !rigidSubtypeTypeParameters.contains(typeParameter.symbol),
           let variable = typeVarBySymbol[typeParameter.symbol]
        {
            return [VariableConstraint(
                kind: .subtype,
                left: .variable(variable),
                right: .type(typeSystem.makeNullable(supertype)),
                blameRange: blameRange
            )]
        }

        if case let .classType(superClass) = supertypeKind,
           superClass.classSymbol == typeSystem.comparableInterfaceSymbol,
           superClass.args.count == 1,
           let superArgument = typeArgInnerType(superClass.args[0]),
           containsTypeVariable(superArgument, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem),
           let actualArgument = comparableArgument(of: subtype, typeSystem: typeSystem)
        {
            return decomposeSubtypeConstraintImpl(
                subtype: actualArgument,
                supertype: superArgument,
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange,
                depth: depth + 1,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )
        }

        if containsTypeVariable(subtype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
            || containsTypeVariable(supertype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
        {
            if case .functionType = typeSystem.kind(of: subtype),
               let function = typeSystem.nominalFunctionType(for: supertype)
            {
                return decomposeSubtypeConstraintImpl(
                    subtype: subtype, supertype: typeSystem.make(.functionType(function)),
                    typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                    blameRange: blameRange, depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                )
            }
            if case let .functionType(superFunction) = supertypeKind,
               let function = typeSystem.nominalFunctionType(for: subtype)
                   ?? nominalFunctionTypeThroughInheritance(
                       subtype,
                       matchingArityOf: superFunction,
                       typeSystem: typeSystem
                   )
            {
                return decomposeSubtypeConstraintImpl(
                    subtype: typeSystem.make(.functionType(function)), supertype: supertype,
                    typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                    blameRange: blameRange, depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                )
            }
        }

        if case let .classType(superClass) = supertypeKind,
           !typeSystem.allTypeArguments(for: superClass).isEmpty,
           (containsTypeVariable(supertype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
               || typeSystem.allTypeArguments(for: superClass).contains(where: { arg in
                   switch arg {
                   case .in, .out:
                       true
                   case .invariant, .star:
                       false
                   }
               }))
        {
            let subtypeKind = typeSystem.kind(of: subtype)
            let receiverBounds: [TypeID] = switch subtypeKind {
            case let .typeParam(parameter):
                parameter.capture.map { [$0.upper] }
                    ?? typeSystem.declaredUpperBounds(for: parameter.symbol)
            case let .intersection(parts):
                parts
            default:
                []
            }
            let matchingBounds = receiverBounds.filter { bound in
                guard case let .classType(boundClass) = typeSystem.kind(of: bound) else { return false }
                return typeSystem.isNominalSubtypeSymbol(boundClass.classSymbol, of: superClass.classSymbol)
            }
            if !matchingBounds.isEmpty {
                return matchingBounds.flatMap { bound in
                    decomposeSubtypeConstraintImpl(
                        subtype: bound, supertype: supertype,
                        typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                        blameRange: blameRange, depth: depth + 1,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                }
            }
            if superClass.classSymbol == typeSystem.functionInterfaceSymbol,
               case let .functionType(subFunction) = subtypeKind,
               superClass.args.count == 1,
               let returnArg = superClass.args.first
            {
                switch returnArg {
                case let .out(type), let .invariant(type):
                    return decomposeSubtypeConstraintImpl(
                        subtype: subFunction.returnType,
                        supertype: type,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                case .in, .star:
                    break
                }
            }
            // A callable reference (`::f`) also satisfies the reflective
            // `KCallable<R>` / `KFunction<R>` view — both interfaces carry
            // only the return type, so the bound decomposes the same way the
            // `Function<R>` case above does (KUU-4088). Only references get
            // this reading: plain lambdas do not implement KCallable, so they
            // keep falling through to the nominal subtype check that rejects
            // them.
            if superClass.classSymbol == typeSystem.kCallableInterfaceSymbol
                || superClass.classSymbol == typeSystem.kFunctionInterfaceSymbol,
               case let .functionType(subFunction) = subtypeKind,
               subFunction.isCallableReference,
               superClass.args.count == 1,
               let returnArg = superClass.args.first
            {
                switch returnArg {
                case let .out(type), let .invariant(type):
                    return decomposeSubtypeConstraintImpl(
                        subtype: subFunction.returnType,
                        supertype: type,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                case .in, .star:
                    break
                }
            }
            if case let .kClassType(subKClass) = subtypeKind,
               superClass.classSymbol == typeSystem.kClassInterfaceSymbol,
               subKClass.nullability == superClass.nullability || superClass.nullability == .nullable,
               let superArg = superClass.args.first
            {
                return decomposeTypeArgConstraintImpl(
                    subArg: .invariant(subKClass.argument),
                    superArg: superArg,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                )
            }
            if case let .classType(subClass) = subtypeKind,
               let alignedSubtype = alignNominalSubtype(
                   subClass,
                   to: superClass.classSymbol,
                   targetNullability: superClass.nullability,
                   typeSystem: typeSystem
               ),
               case let .classType(alignedClass) = typeSystem.kind(of: alignedSubtype),
               typeSystem.allTypeArguments(for: alignedClass).count == typeSystem.allTypeArguments(for: superClass).count
            {
                if subClass.classSymbol != superClass.classSymbol,
                   let liftedSubtype = liftClassType(
                       subClass,
                       to: superClass.classSymbol,
                       typeSystem: typeSystem
                   ),
                   liftedSubtype != subtype
                {
                    return decomposeSubtypeConstraintImpl(
                        subtype: liftedSubtype,
                        supertype: supertype,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                }
                let subArguments = typeSystem.allTypeArguments(for: alignedClass)
                let superArguments = typeSystem.allTypeArguments(for: superClass)
                let declarationVariances = typeSystem.allTypeParameterVariances(for: superClass.classSymbol)
                guard subClass.classSymbol == superClass.classSymbol,
                      subArguments.count == superArguments.count
                else {
                    return [VariableConstraint(
                        kind: .subtype,
                        left: .type(subtype),
                        right: .type(supertype),
                        blameRange: blameRange
                    )]
                }
                var result: [VariableConstraint] = []
                for (index, (subArg, superArg)) in zip(subArguments, superArguments).enumerated() {
                    let subStarUpperBound: TypeID? = if case .star = subArg {
                        declaredStarProjectionUpperBound(
                            classSymbol: subClass.classSymbol,
                            argumentIndex: index,
                            typeSystem: typeSystem
                        )
                    } else {
                        nil
                    }
                    let decomposed = decomposeTypeArgConstraintImpl(
                        subArg: subArg,
                        superArg: superArg,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        declarationVariance: declarationVariances.indices.contains(index)
                            ? declarationVariances[index] : .invariant,
                        subStarUpperBound: subStarUpperBound,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                    result.append(contentsOf: decomposed)
                }
                return result
            }
            if case let .classType(subClass) = subtypeKind,
               let liftedSubtype = liftClassType(
                   subClass,
                   to: superClass.classSymbol,
                   typeSystem: typeSystem
               ),
               liftedSubtype != subtype
            {
                return decomposeSubtypeConstraintImpl(
                    subtype: liftedSubtype,
                    supertype: supertype,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                )
            }
        }

        if case let .kClassType(superKClass) = supertypeKind,
           containsTypeVariable(supertype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem),
           case let .kClassType(subKClass) = typeSystem.kind(of: subtype),
           subKClass.nullability == superKClass.nullability || superKClass.nullability == .nullable
        {
            return decomposeTypeArgConstraintImpl(
                subArg: .invariant(subKClass.argument),
                superArg: .invariant(superKClass.argument),
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange,
                depth: depth + 1,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )
        }

        // Case 3: either side is a function type with type variables in
        // params/return. Invariant generic arguments decompose in both
        // directions. The reverse direction can place the variable-bearing
        // function on the subtype side, for example:
        // `(T) -> Unit <: (String) -> Unit` from
        // `Box<(String) -> Unit> <: Box<(T) -> Unit>`.
        // Leaving that as a type-to-type constraint asks isSubtype to compare
        // the unresolved T before the solver applies its bounds.
        if case let .functionType(superFunc) = supertypeKind,
           containsTypeVariable(subtype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
               || containsTypeVariable(supertype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
        {
            let subtypeKind = typeSystem.kind(of: subtype)
            // A function type's context receivers and receiver are
            // interchangeable with leading parameters: `context(C) (A) -> B`,
            // `C.(A) -> B`, and `(C, A) -> B` share the same Kotlin type shape
            // (mirroring isSubtype's folded effective-parameter list in
            // Subtyping.swift, KUU-4098). Align each side's effective
            // parameter list — context receivers first, then the receiver,
            // then value parameters — and decompose pairwise, contravariantly.
            let effectiveParams: [TypeID] = if case let .functionType(subFunc) = subtypeKind {
                subFunc.contextReceivers + (subFunc.receiver.map { [$0] } ?? []) + subFunc.params
            } else {
                []
            }
            let superEffectiveParams = superFunc.contextReceivers
                + (superFunc.receiver.map { [$0] } ?? []) + superFunc.params
            if case let .typeParam(subParameter) = subtypeKind,
               subParameter.capture == nil
            {
                let functionBounds = typeSystem.declaredUpperBounds(for: subParameter.symbol)
                    .filter { bound in
                        guard case let .functionType(boundFunction) = typeSystem.kind(of: bound)
                        else { return false }
                        let boundParams = boundFunction.contextReceivers
                            + (boundFunction.receiver.map { [$0] } ?? []) + boundFunction.params
                        return boundParams.count == superEffectiveParams.count
                            && (superFunc.isSuspend || !boundFunction.isSuspend)
                            && !(superFunc.isCallableReference && !boundFunction.isCallableReference)
                            && typeSystem.nullabilitySubtype(
                                boundFunction.nullability, superFunc.nullability
                            )
                    }
                if functionBounds.count == 1, let bound = functionBounds.first {
                    return decomposeSubtypeConstraintImpl(
                        subtype: bound, supertype: supertype,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                }
            }
            if case let .functionType(subFunc) = subtypeKind,
               effectiveParams.count == superEffectiveParams.count,
               superFunc.isSuspend || !subFunc.isSuspend,
               !(superFunc.isCallableReference && !subFunc.isCallableReference),
               typeSystem.nullabilitySubtype(subFunc.nullability, superFunc.nullability)
            {
                var result: [VariableConstraint] = []
                for (subParam, superParam) in zip(effectiveParams, superEffectiveParams) {
                    result.append(contentsOf: decomposeSubtypeConstraintImpl(
                        subtype: superParam,
                        supertype: subParam,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1
                    ))
                }
                result.append(contentsOf: decomposeSubtypeConstraintImpl(
                    subtype: subFunc.returnType,
                    supertype: superFunc.returnType,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                ))
                return result
            }
        }

        let subtypeKind = typeSystem.kind(of: subtype)
        // A bare type parameter on the caller-derived side is rigid: its
        // symbol can coincide with the candidate's inference variable (for a
        // recursive call it *is* the same declaration parameter), but it is
        // not bindable — `T <: KProperty0<V>` must fail rather than solving
        // as `V := KProperty0<V>` (KUU-3960).
        if case let .typeParam(typeParam) = subtypeKind,
           typeParam.capture == nil,
           !rigidSubtypeTypeParameters.contains(typeParam.symbol),
           let variable = typeVarBySymbol[typeParam.symbol]
        {
            return [VariableConstraint(
                kind: .subtype,
                left: .variable(variable),
                right: .type(supertype),
                blameRange: blameRange
            )]
        }

        if case let .classType(subClass) = subtypeKind,
           !typeSystem.allTypeArguments(for: subClass).isEmpty,
           containsTypeVariable(subtype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem)
        {
            if case let .classType(superClass) = supertypeKind,
               subClass.classSymbol == superClass.classSymbol,
               typeSystem.allTypeArguments(for: subClass).count == typeSystem.allTypeArguments(for: superClass).count,
               typeSystem.nullabilitySubtype(subClass.nullability, superClass.nullability)
            {
                let subtypeArguments = typeSystem.allTypeArguments(for: subClass)
                let supertypeArguments = typeSystem.allTypeArguments(for: superClass)
                let declarationVariances = typeSystem.allTypeParameterVariances(for: superClass.classSymbol)
                var result: [VariableConstraint] = []
                for (index, (subArg, superArg)) in zip(subtypeArguments, supertypeArguments).enumerated() {
                    let subStarUpperBound: TypeID? = if case .star = subArg {
                        declaredStarProjectionUpperBound(
                            classSymbol: subClass.classSymbol,
                            argumentIndex: index,
                            typeSystem: typeSystem
                        )
                    } else {
                        nil
                    }
                    let decomposed = decomposeTypeArgConstraintImpl(
                        subArg: subArg,
                        superArg: superArg,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: typeSystem,
                        blameRange: blameRange,
                        depth: depth + 1,
                        declarationVariance: declarationVariances.indices.contains(index)
                            ? declarationVariances[index] : .invariant,
                        subStarUpperBound: subStarUpperBound,
                        rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                        rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                    )
                    result.append(contentsOf: decomposed)
                }
                return result
            }
            if case let .classType(superClass) = supertypeKind,
               subClass.classSymbol != superClass.classSymbol,
               let liftedSubtype = liftClassType(
                   subClass,
                   to: superClass.classSymbol,
                   typeSystem: typeSystem
               ),
               liftedSubtype != subtype
            {
                return decomposeSubtypeConstraintImpl(
                    subtype: liftedSubtype,
                    supertype: supertype,
                    typeVarBySymbol: typeVarBySymbol,
                    typeSystem: typeSystem,
                    blameRange: blameRange,
                    depth: depth + 1,
                    rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                    rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
                )
            }
        }

        if case let .kClassType(subKClass) = subtypeKind,
           containsTypeVariable(subtype, typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem),
           case let .kClassType(superKClass) = supertypeKind,
           subKClass.nullability == superKClass.nullability || superKClass.nullability == .nullable
        {
            return decomposeTypeArgConstraintImpl(
                subArg: .invariant(subKClass.argument),
                superArg: .invariant(superKClass.argument),
                typeVarBySymbol: typeVarBySymbol,
                typeSystem: typeSystem,
                blameRange: blameRange,
                depth: depth + 1,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )
        }

        return [VariableConstraint(
            kind: .subtype,
            left: .type(subtype),
            right: .type(supertype),
            blameRange: blameRange
        )]
    }

    private func alignNominalSubtype(
        _ subtype: ClassType,
        to superSymbol: SymbolID,
        targetNullability: Nullability,
        typeSystem: TypeSystem
    ) -> TypeID? {
        let sameSymbol = subtype.classSymbol == superSymbol
        let nullabilityOk = typeSystem.nullabilitySubtype(subtype.nullability, targetNullability)
        // Preserve the original short-circuit evaluation order: the nominal
        // closure is only computed for distinct symbols, and never when
        // nullability already fails.
        let reachable = nullabilityOk && !sameSymbol
            && typeSystem.isNominalSubtypeSymbol(subtype.classSymbol, of: superSymbol)
        switch LeanNominalAlignmentPlanner.decide(
            nullabilityOk: nullabilityOk,
            sameSymbol: sameSymbol,
            reachable: reachable
        ) {
        case .reject:
            return nil
        case .direct:
            return typeSystem.make(.classType(subtype))
        case .lifted:
            let substitutedArgs = typeSystem.liftedNominalSupertypeArgs(from: subtype, to: superSymbol) ?? []
            return typeSystem.make(.classType(typeSystem.classType(
                for: superSymbol,
                arguments: substitutedArgs,
                nullability: subtype.nullability
            )))
        }
    }

    func liftClassType(
        _ subtype: ClassType,
        to targetSymbol: SymbolID,
        typeSystem: TypeSystem
    ) -> TypeID? {
        alignNominalSubtype(
            subtype,
            to: targetSymbol,
            targetNullability: subtype.nullability,
            typeSystem: typeSystem
        )
    }

    private func nominalFunctionTypeThroughInheritance(
        _ subtype: TypeID,
        matchingArityOf function: FunctionType,
        typeSystem: TypeSystem
    ) -> FunctionType? {
        guard case let .classType(subClass) = typeSystem.kind(of: subtype) else {
            return nil
        }
        let arity = function.contextReceivers.count
            + (function.receiver.map { [$0] } ?? []).count + function.params.count
        guard let lifted = typeSystem.inheritedFunctionInterfaceClassType(
            of: subClass,
            arity: arity,
            isSuspend: function.isSuspend
        ) else {
            return nil
        }
        return typeSystem.nominalFunctionType(for: typeSystem.make(.classType(lifted)))
    }

    private func decomposeTypeArgConstraintImpl(
        subArg: TypeArg,
        superArg: TypeArg,
        typeVarBySymbol: [SymbolID: TypeVarID],
        typeSystem: TypeSystem,
        blameRange: SourceRange?,
        depth: Int,
        declarationVariance: TypeVariance = .invariant,
        subStarUpperBound: TypeID? = nil,
        rigidSubtypeTypeParameters: Set<SymbolID> = [],
        rigidSupertypeTypeParameters: Set<SymbolID> = []
    ) -> [VariableConstraint] {
        // Kotlin declaration-site variance applies even when source syntax uses
        // invariant type arguments (`Sequence<T>` is still covariant because
        // Sequence declares `out T`). Without this projection, a generic
        // source-backed return such as Sequence<Int> cannot flow into
        // Sequence<Any> during type-variable solving.
        // Star projections carry their own variance, so projecting them would hide the
        // dedicated star handling below and leave type variables unconstrained.
        let involvesStar = isStarProjection(subArg) || isStarProjection(superArg)
        let projectedSubArg = involvesStar
            ? subArg
            : applyDeclarationVariance(subArg, declarationVariance: declarationVariance)
        let projectedSuperArg = involvesStar
            ? superArg
            : applyDeclarationVariance(superArg, declarationVariance: declarationVariance)

        switch (projectedSubArg, projectedSuperArg) {
        case let (.invariant(subInner), .invariant(superInner)):
            // Invariant: both directions (equality). The rigid sets follow
            // the side each symbol came from, so the flipped direction swaps
            // them: caller-derived symbols stay rigid whichever way the
            // constraint decomposes (KUU-4461).
            var result = decomposeSubtypeConstraintImpl(
                subtype: subInner, supertype: superInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )
            result.append(contentsOf: decomposeSubtypeConstraintImpl(
                subtype: superInner, supertype: subInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSupertypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSubtypeTypeParameters
            ))
            return result

        case let (.invariant(subInner), .out(superInner)),
             let (.out(subInner), .out(superInner)):
            return decomposeSubtypeConstraintImpl(
                subtype: subInner, supertype: superInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )

        case let (.invariant(subInner), .in(superInner)),
             let (.in(subInner), .in(superInner)):
            return decomposeSubtypeConstraintImpl(
                subtype: superInner, supertype: subInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSupertypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSubtypeTypeParameters
            )

        case let (.star, .invariant(superInner)), let (.star, .out(superInner)):
            let starUpperBound = subStarUpperBound
                ?? starProjectionUpperBound(for: superInner, typeSystem: typeSystem)
            return decomposeSubtypeConstraintImpl(
                subtype: starUpperBound, supertype: superInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            ) + decomposeSubtypeConstraintImpl(
                subtype: superInner, supertype: starUpperBound,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSupertypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSubtypeTypeParameters
            )

        case let (.out(_), .in(superInner)):
            // `Context<out X>` <: `Context<in T>` requires `T <: CAP` where the
            // `out` projection captures with lower bound `Nothing` — only
            // `Nothing` itself satisfies that containment, so an inferred `T`
            // collapses to `Nothing` (JVM then throws
            // `KotlinNothingValueException` on the value edge, KUU-3792).
            return decomposeSubtypeConstraintImpl(
                subtype: superInner, supertype: typeSystem.nothingType,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth + 1,
                rigidSubtypeTypeParameters: rigidSupertypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSubtypeTypeParameters
            )

        case let (.in(_), .out(superInner)):
            return decomposeSubtypeConstraintImpl(
                subtype: typeSystem.nullableAnyType, supertype: superInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth + 1,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )

        default:
            let subInner: TypeID
            let superInner: TypeID
            switch subArg {
            case let .invariant(t), let .out(t), let .in(t): subInner = t
            case .star: return []
            }
            switch superArg {
            case let .invariant(t), let .out(t), let .in(t): superInner = t
            case .star: return []
            }
            var fallback = decomposeSubtypeConstraintImpl(
                subtype: subInner, supertype: superInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSubtypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSupertypeTypeParameters
            )
            fallback.append(contentsOf: decomposeSubtypeConstraintImpl(
                subtype: superInner, supertype: subInner,
                typeVarBySymbol: typeVarBySymbol, typeSystem: typeSystem,
                blameRange: blameRange, depth: depth,
                rigidSubtypeTypeParameters: rigidSupertypeTypeParameters,
                rigidSupertypeTypeParameters: rigidSubtypeTypeParameters
            ))
            return fallback
        }
    }

    private func isStarProjection(_ arg: TypeArg) -> Bool {
        if case .star = arg { return true }
        return false
    }

    func applyDeclarationVariance(
        _ arg: TypeArg,
        declarationVariance: TypeVariance
    ) -> TypeArg {
        switch declarationVariance {
        case .invariant:
            return arg
        case .out:
            switch arg {
            case let .invariant(type), let .out(type):
                return .out(type)
            case .in, .star:
                return arg
            }
        case .in:
            switch arg {
            case let .invariant(type), let .in(type):
                return .in(type)
            case .out, .star:
                return arg
            }
        }
    }

    func isConstraintSatisfiedWithoutVariables(
        _ constraint: VariableConstraint,
        typeSystem: TypeSystem
    ) -> Bool {
        guard case let .type(lhs) = constraint.left,
              case let .type(rhs) = constraint.right
        else {
            return false
        }
        switch constraint.kind {
        case .subtype:
            return typeSystem.isSubtype(lhs, rhs)
        case .equal:
            return typeSystem.isSubtype(lhs, rhs) && typeSystem.isSubtype(rhs, lhs)
        case .supertype:
            return typeSystem.isSubtype(rhs, lhs)
        }
    }
}
