public extension TypeSystem {
    internal func nullabilitySuffix(_ nullability: Nullability) -> String {
        switch nullability {
        case .nullable: "?"
        case .platformType: "!"
        case .nonNull: ""
        }
    }

    internal func renderType(_ type: TypeID) -> String {
        switch kind(of: type) {
        case .error:
            return "<error>"
        case .unit:
            return "Unit"
        case .nullableUnit:
            return "Unit?"
        case .platformUnit:
            return "Unit!"
        case let .nothing(nullability):
            return "Nothing\(nullabilitySuffix(nullability))"
        case let .any(nullability):
            return "Any\(nullabilitySuffix(nullability))"
        case let .stringStruct(nullability):
            return "String\(nullabilitySuffix(nullability))"
        case let .primitive(primitive, nullability):
            let base = primitive.kotlinName
            return "\(base)\(nullabilitySuffix(nullability))"
        case let .classType(classType):
            let allArguments = allTypeArguments(for: classType)
            let args = if allArguments.isEmpty {
                ""
            } else {
                "<" + allArguments.map(renderTypeArg).joined(separator: ", ") + ">"
            }
            return "Class#\(classType.classSymbol.rawValue)\(args)\(nullabilitySuffix(classType.nullability))"
        case let .typeParam(typeParam):
            if let capture = typeParam.capture {
                return "Captured[\(renderType(capture.lower))..\(renderType(capture.upper))]\(nullabilitySuffix(typeParam.nullability))"
            }
            return "T#\(typeParam.symbol.rawValue)\(nullabilitySuffix(typeParam.nullability))"
        case let .functionType(functionType):
            let contextPrefix = if functionType.contextReceivers.isEmpty {
                ""
            } else {
                "context(" + functionType.contextReceivers.map(renderType).joined(separator: ", ") + ") "
            }
            let receiverPrefix = if let receiver = functionType.receiver {
                "\(renderType(receiver))."
            } else {
                ""
            }
            let suspendPrefix = functionType.isSuspend ? "suspend " : ""
            let params = functionType.params.map(renderType).joined(separator: ", ")
            let retType = renderType(functionType.returnType)
            let core = "\(contextPrefix)\(suspendPrefix)\(receiverPrefix)(\(params)) -> \(retType)"
            let suffix = nullabilitySuffix(functionType.nullability)
            // A nullable function type needs its own parens so it stays
            // distinct from a non-nullable function returning a nullable
            // value: `((Int) -> Int)?` vs. `(Int) -> Int?`. Only the
            // function type's own nullability triggers this — the return
            // type's suffix is already inside `retType`.
            return functionType.nullability == .nonNull ? "\(core)\(suffix)" : "(\(core))\(suffix)"
        case let .kClassType(kClassType):
            return "KClass<\(renderType(kClassType.argument))>\(nullabilitySuffix(kClassType.nullability))"
        case let .intersection(parts):
            return parts.map(renderType).joined(separator: " & ")
        }
    }

    internal func renderConstraintType(_ type: TypeID) -> String {
        switch kind(of: type) {
        case let .classType(classType) where classType.classSymbol == numberClassSymbol:
            return "Number\(nullabilitySuffix(classType.nullability))"
        case let .classType(classType) where classType.classSymbol == comparableInterfaceSymbol:
            let allArguments = allTypeArguments(for: classType)
            let args = allArguments.isEmpty
                ? ""
                : "<" + allArguments.map(renderConstraintTypeArg).joined(separator: ", ") + ">"
            return "Comparable\(args)\(nullabilitySuffix(classType.nullability))"
        case let .intersection(parts):
            return parts.map(renderConstraintType).joined(separator: " & ")
        default:
            return renderType(type)
        }
    }

    private func renderConstraintTypeArg(_ arg: TypeArg) -> String {
        switch arg {
        case let .invariant(type):
            renderConstraintType(type)
        case let .out(type):
            "out \(renderConstraintType(type))"
        case let .in(type):
            "in \(renderConstraintType(type))"
        case .star:
            "*"
        }
    }

    private func renderTypeArg(_ arg: TypeArg) -> String {
        switch arg {
        case let .invariant(type):
            renderType(type)
        case let .out(type):
            "out \(renderType(type))"
        case let .in(type):
            "in \(renderType(type))"
        case .star:
            "*"
        }
    }

    func makeTypeVarBySymbol(_ symbols: [SymbolID]) -> [SymbolID: TypeVarID] {
        var mapping: [SymbolID: TypeVarID] = [:]
        for (index, symbol) in symbols.enumerated() {
            mapping[symbol] = TypeVarID(rawValue: Int32(index))
        }
        if !mapping.isEmpty {
            attribution?.increment(.genericInstantiations)
        }
        return mapping
    }

    struct VarianceProjectionResult {
        public let covariantSubstitution: [TypeVarID: TypeID]
        public let writeForbiddenSymbols: Set<SymbolID>
        public let nullableWriteSymbols: Set<SymbolID>
    }

    private func effectiveUpperBound(for symbol: SymbolID) -> TypeID {
        let bounds = declaredUpperBounds(for: symbol)
        if bounds.isEmpty { return nullableAnyType }
        if bounds.count == 1 { return bounds[0] }
        return make(.intersection(bounds))
    }

    func buildVarianceProjectionSubstitutions(
        receiverType: TypeID,
        signature: FunctionSignature,
        symbols: SymbolTable
    ) -> VarianceProjectionResult? {
        if case let .intersection(parts) = kind(of: receiverType) {
            let projections = parts.compactMap {
                buildVarianceProjectionSubstitutions(receiverType: $0, signature: signature, symbols: symbols)
            }
            guard !projections.isEmpty else { return nil }
            var covariantSubstitution: [TypeVarID: TypeID] = [:]
            var writeForbiddenSymbols: Set<SymbolID> = []
            var nullForbiddenSymbols: Set<SymbolID> = []
            for projection in projections {
                covariantSubstitution.merge(projection.covariantSubstitution) { glb([$0, $1]) }
                writeForbiddenSymbols.formUnion(projection.writeForbiddenSymbols)
                nullForbiddenSymbols.formUnion(projection.writeForbiddenSymbols.subtracting(projection.nullableWriteSymbols))
            }
            return VarianceProjectionResult(
                covariantSubstitution: covariantSubstitution,
                writeForbiddenSymbols: writeForbiddenSymbols,
                nullableWriteSymbols: writeForbiddenSymbols.subtracting(nullForbiddenSymbols)
            )
        }
        guard case var .classType(classType) = kind(of: receiverType) else {
            return nil
        }
        var nullableWriteSymbols: Set<SymbolID> = []
        if signature.classTypeParameterCount > 0,
           let receiver = signature.receiverType,
           case let .classType(declared) = kind(of: receiver),
           declared.classSymbol != classType.classSymbol
        {
            let parameters = allTypeParameterSymbols(for: classType.classSymbol)
            var captureIdentities: Set<Int> = []
            let capturedArguments = allTypeArguments(for: classType).enumerated().map { index, argument -> TypeArg in
                guard parameters.indices.contains(index) else { return argument }
                let parameter = parameters[index]
                let lower: TypeID
                let upper: TypeID
                let writeForbidden: Bool
                switch argument {
                case .invariant:
                    return argument
                case let .out(type):
                    lower = nothingType
                    upper = type
                    writeForbidden = true
                case let .in(type):
                    lower = type
                    upper = effectiveUpperBound(for: parameter)
                    writeForbidden = false
                case .star:
                    lower = nothingType
                    upper = effectiveUpperBound(for: parameter)
                    writeForbidden = true
                }
                let captured = makeProjectedReceiverCapture(
                    receiverType: receiverType,
                    parameter: parameter,
                    lower: lower,
                    upper: upper,
                    writeForbidden: writeForbidden,
                    argumentIndex: index
                )
                if case let .typeParam(parameter) = kind(of: captured), let capture = parameter.capture {
                    captureIdentities.insert(capture.identity)
                }
                return .invariant(makeNonNullable(captured))
            }
            let capturedReceiver = self.classType(
                for: classType.classSymbol, arguments: capturedArguments, nullability: classType.nullability
            )
            guard let lifted = liftedNominalSupertypeArgs(from: capturedReceiver, to: declared.classSymbol) else {
                return nil
            }
            classType = self.classType(
                for: declared.classSymbol, arguments: lifted, nullability: classType.nullability
            )
            let declaredParameters = allTypeParameterSymbols(for: declared.classSymbol)
            for (index, argument) in lifted.enumerated() where declaredParameters.indices.contains(index) {
                if case let .invariant(type) = argument,
                   case let .typeParam(parameter) = kind(of: type),
                   parameter.nullability == .nullable, let capture = parameter.capture,
                   captureIdentities.contains(capture.identity) {
                    nullableWriteSymbols.insert(declaredParameters[index])
                }
            }
        }
        let typeParamSymbols = allTypeParameterSymbols(for: classType.classSymbol)
        let arguments = allTypeArguments(for: classType)
        guard !typeParamSymbols.isEmpty, !arguments.isEmpty else { return nil }

        let hasProjection = arguments.contains { arg in
            switch arg {
            case .out, .in, .star: true
            case let .invariant(type):
                if case let .typeParam(parameter) = kind(of: type) { parameter.capture != nil } else { false }
            }
        }
        guard hasProjection else { return nil }

        let typeVarBySymbol = makeTypeVarBySymbol(signature.typeParameterSymbols)
        var covariantSub = typeVarBySymbol.isEmpty ? [:] : [TypeVarID: TypeID]()
        var writeForbidden: Set<SymbolID> = []

        for (index, arg) in arguments.enumerated() {
            guard index < typeParamSymbols.count else { break }
            let tpSymbol = typeParamSymbols[index]
            guard let typeVar = typeVarBySymbol[tpSymbol] else { continue }
            let resolved = resolveVarianceArg(arg, tpSymbol: tpSymbol)
            covariantSub[typeVar] = resolved.type
            if resolved.writeForbidden { writeForbidden.insert(tpSymbol) }
        }

        return VarianceProjectionResult(
            covariantSubstitution: covariantSub,
            writeForbiddenSymbols: writeForbidden,
            nullableWriteSymbols: nullableWriteSymbols
        )
    }

    private func resolveVarianceArg(
        _ arg: TypeArg, tpSymbol: SymbolID
    ) -> (type: TypeID, writeForbidden: Bool) {
        switch arg {
        case let .invariant(type):
            if case let .typeParam(parameter) = kind(of: type), let capture = parameter.capture {
                let upper = parameter.nullability == .nullable ? makeNullable(capture.upper) : capture.upper
                return (upper, capture.writeForbidden)
            }
            return (type, false)
        case let .out(type):
            return (type, true)
        case .in:
            return (effectiveUpperBound(for: tpSymbol), false)
        case .star:
            return (effectiveUpperBound(for: tpSymbol), true)
        }
    }

    func checkVarianceViolationInParameters(
        signature: FunctionSignature,
        writeForbiddenSymbols: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID> = [],
        argumentTypes: [TypeID] = [],
        parameterMapping: [Int: Int] = [:]
    ) -> Int? {
        guard !writeForbiddenSymbols.isEmpty else { return nil }
        let parameterCount = signature.parameterTypes.count
        var suppliedIndicesByParameter: [Int: [Int]] = [:]
        for (index, paramType) in signature.parameterTypes.enumerated() {
            // Keep the short signatures and first-error path on the original
            // scan. Only index the remaining parameters if a longer signature
            // actually reaches its second parameter.
            if index == 1, parameterCount > 2 {
                for (argumentIndex, parameterIndex) in parameterMapping
                where parameterIndex > 0 && parameterIndex < parameterCount {
                    suppliedIndicesByParameter[parameterIndex, default: []].append(argumentIndex)
                }
            }
            let suppliedIndices: [Int]
            if index == 0 || parameterCount <= 2 {
                suppliedIndices = parameterMapping.compactMap { $0.value == index ? $0.key : nil }
            } else {
                suppliedIndices = suppliedIndicesByParameter[index] ?? []
            }
            let acceptsNull: Bool
            if case let .typeParam(parameter) = kind(of: paramType) {
                acceptsNull = parameter.nullability == .nullable || nullableWriteSymbols.contains(parameter.symbol)
            } else {
                acceptsNull = false
            }
            if !suppliedIndices.isEmpty,
               suppliedIndices.allSatisfy({ argumentIndex in
                   guard argumentTypes.indices.contains(argumentIndex) else { return false }
                   let type = argumentTypes[argumentIndex]
                   return type == nothingType || (acceptsNull && type == nullableNothingType)
               }) {
                continue
            }
            let unsafeVarianceSymbols = signature.valueParameterUnsafeVarianceTypeParameterSymbols.indices.contains(index)
                ? signature.valueParameterUnsafeVarianceTypeParameterSymbols[index]
                : []
            for symbol in writeForbiddenSymbols
            where typeContainsTypeParam(paramType, symbol: symbol) && !unsafeVarianceSymbols.contains(symbol) {
                return index
            }
        }
        return nil
    }

    func substituteTypeParameters(
        in type: TypeID,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID]
    ) -> TypeID {
        // An empty mapping cannot replace any leaf; all composite cases
        // retain the original TypeID when every child is unchanged.
        guard !substitution.isEmpty, !typeVarBySymbol.isEmpty else { return type }
        let kind = kind(of: type)
        switch kind {
        case let .typeParam(typeParam):
            // SemaProofs.NullabilityRules.free_variables_preserved and
            // captures_preserved prove .original for these inputs, regardless
            // of occurrence/replacement nullability. There is no decision
            // to ask Lean for until an uncaptured variable has a replacement.
            guard typeParam.capture == nil,
                  let variable = typeVarBySymbol[typeParam.symbol],
                  let concrete = substitution[variable]
            else { return type }
            let paramNullability: LeanSubstituteNullabilityPlanner.ParamNullability
            switch typeParam.nullability {
            case .nullable: paramNullability = .nullable
            case .platformType: paramNullability = .platformType
            case .nonNull: paramNullability = .nonNull
            }
            let outcome = LeanSubstituteNullabilityPlanner.decide(
                hasCapture: false,
                hasEntry: true,
                nullability: paramNullability,
                concreteNullable: nullability(of: concrete) == .nullable
            )
            switch outcome {
            case .original:
                return type
            case .wrapNullable:
                return makeNullable(concrete)
            case .useConcretePlain:
                return concrete
            case .adjustToPlatform:
                return withNullability(.platformType, for: concrete)
            case .useConcreteNonNull:
                return concrete
            }

        case let .classType(classType):
            let newArgs = classType.args.map {
                substituteTypeArg($0, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
            }
            let newEnclosingTypeArgs = classType.enclosingTypeArgs.map {
                substituteTypeArg($0, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
            }
            if newArgs == classType.args && newEnclosingTypeArgs == classType.enclosingTypeArgs {
                return type
            }
            return make(.classType(ClassType(
                classSymbol: classType.classSymbol,
                args: newArgs,
                enclosingTypeArgs: newEnclosingTypeArgs,
                nullability: classType.nullability
            )))

        case let .functionType(functionType):
            return substituteFunctionType(
                functionType, originalType: type,
                substitution: substitution, typeVarBySymbol: typeVarBySymbol
            )

        case let .kClassType(kClassType):
            let newArg = substituteTypeParameters(
                in: kClassType.argument,
                substitution: substitution,
                typeVarBySymbol: typeVarBySymbol
            )
            if newArg == kClassType.argument { return type }
            return make(.kClassType(KClassType(argument: newArg, nullability: kClassType.nullability)))

        case let .intersection(parts):
            let newParts = parts.map { part in
                substituteTypeParameters(
                    in: part,
                    substitution: substitution,
                    typeVarBySymbol: typeVarBySymbol
                )
            }
            if newParts == parts {
                return type
            }
            let hasNonNullPart = newParts.contains { isDefinitelyNonNull($0) }
            let narrowedParts = hasNonNullPart
                ? newParts.map { part in
                    nullability(of: part) == .nonNull
                        ? part
                        : withNullability(.nonNull, for: part)
                }
                : newParts
            return make(.intersection(narrowedParts))

        default:
            return type
        }
    }

    func substitutingTypeParameterSymbols(_ arg: TypeArg, mapping: [SymbolID: SymbolID]) -> TypeArg {
        let orderedOldSymbols = mapping.keys.sorted { $0.rawValue < $1.rawValue }
        let typeVarBySymbol = makeTypeVarBySymbol(orderedOldSymbols)
        var substitution: [TypeVarID: TypeID] = [:]
        for (oldSymbol, variable) in typeVarBySymbol {
            guard let replacement = mapping[oldSymbol] else { continue }
            substitution[variable] = make(.typeParam(TypeParamType(symbol: replacement, nullability: .nonNull)))
        }
        return substituteTypeArg(arg, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
    }

    private func substituteTypeArg(
        _ arg: TypeArg,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID]
    ) -> TypeArg {
        switch arg {
        case let .invariant(inner):
            .invariant(substituteTypeParameters(in: inner, substitution: substitution, typeVarBySymbol: typeVarBySymbol))
        case let .out(inner):
            .out(substituteTypeParameters(in: inner, substitution: substitution, typeVarBySymbol: typeVarBySymbol))
        case let .in(inner):
            .in(substituteTypeParameters(in: inner, substitution: substitution, typeVarBySymbol: typeVarBySymbol))
        case .star:
            .star
        }
    }

    private func substituteFunctionType(
        _ functionType: FunctionType,
        originalType: TypeID,
        substitution: [TypeVarID: TypeID],
        typeVarBySymbol: [SymbolID: TypeVarID]
    ) -> TypeID {
        let sub = { [self] (t: TypeID) in
            substituteTypeParameters(in: t, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
        }
        let newContextReceivers = functionType.contextReceivers.map { sub($0) }
        let newReceiver = functionType.receiver.map { sub($0) }
        let newParams = functionType.params.map { sub($0) }
        let newReturn = sub(functionType.returnType)
        if newContextReceivers == functionType.contextReceivers,
           newReceiver == functionType.receiver,
           newParams == functionType.params,
           newReturn == functionType.returnType
        {
            return originalType
        }
        return make(.functionType(FunctionType(
            contextReceivers: newContextReceivers,
            receiver: newReceiver, params: newParams, returnType: newReturn,
            isSuspend: functionType.isSuspend, isCallableReference: functionType.isCallableReference,
            nullability: functionType.nullability
        )))
    }
}
