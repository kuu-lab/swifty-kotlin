extension CapturedTypeBounds {
    /// A projected receiver opened for a mixed callback has a declaration
    /// identity and a forbidden write. Property projections may also carry
    /// both, but only an explicitly opened callback owns this scoped authority.
    var isDeclarationBoundProjection: Bool {
        writeForbidden && origin?.receiverDeclaration != nil
            && origin?.role == .openedCallbackReceiver
    }
}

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
        renderProjectedTypeArg(arg, render: renderConstraintType)
    }

    private func renderTypeArg(_ arg: TypeArg) -> String {
        renderProjectedTypeArg(arg, render: renderType)
    }

    private func renderProjectedTypeArg(_ arg: TypeArg, render: (TypeID) -> String) -> String {
        switch arg {
        case let .invariant(type):
            render(type)
        case let .out(type):
            "out \(render(type))"
        case let .in(type):
            "in \(render(type))"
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
        effectiveUpperBound(of: declaredUpperBounds(for: symbol))
    }

    internal func effectiveUpperBound(of bounds: [TypeID]) -> TypeID {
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
        var covariantSub: [TypeVarID: TypeID] = [:]
        var writeForbidden: Set<SymbolID> = []

        for (slot, pair) in zip(typeParamSymbols, arguments).enumerated() {
            let (tpSymbol, arg) = pair
            guard let typeVar = typeVarBySymbol[tpSymbol] else { continue }
            let resolved = resolveVarianceArg(arg, tpSymbol: tpSymbol, owner: classType.classSymbol, slot: slot)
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
        _ arg: TypeArg, tpSymbol: SymbolID, owner: SymbolID, slot: Int
    ) -> (type: TypeID, writeForbidden: Bool) {
        switch arg {
        case let .invariant(type):
            if case let .typeParam(parameter) = kind(of: type), let capture = parameter.capture {
                // An opened receiver is already inside the callback. Its
                // nested member reads must still denote this same capture.
                if capture.isDeclarationBoundProjection {
                    return (type, true)
                }
                let upper = parameter.nullability == .nullable ? makeNullable(capture.upper) : capture.upper
                return (upper, capture.writeForbidden)
            }
            return (type, false)
        case let .out(type):
            return (type, true)
        case .in:
            return (effectiveUpperBound(of: declaredUpperBounds(
                forNominal: owner, parameter: tpSymbol, parameterIndex: slot,
                includeEnclosingParameters: true
            )), false)
        case .star:
            return (effectiveUpperBound(of: declaredUpperBounds(
                forNominal: owner, parameter: tpSymbol, parameterIndex: slot,
                includeEnclosingParameters: true
            )), true)
        }
    }

    /// Only a direct input and output of the same unmarked type parameter
    /// can be checked by sharing a capture. Nested and invariant carriers
    /// still require their ordinary variance proof.
    internal func projectedCallbackParameter(in type: TypeID) -> SymbolID? {
        guard case let .functionType(callback) = kind(of: type),
              callback.inputCount == 1, callback.params == [callback.returnType],
              case let .typeParam(parameter) = kind(of: callback.returnType),
              parameter.nullability != .nullable, parameter.capture == nil
        else { return nil }
        return parameter.symbol
    }

    private func suppliesCapturedCallback(
        _ parameter: SymbolID, in type: TypeID, signature: FunctionSignature,
        substitution: [TypeVarID: TypeID], suppliedIndices: [Int], argumentTypes: [TypeID]
    ) -> Bool {
        guard !substitution.isEmpty, !suppliedIndices.isEmpty,
              projectedCallbackParameter(in: type) == parameter,
              let variable = makeTypeVarBySymbol(signature.typeParameterSymbols)[parameter],
              let witness = substitution[variable],
              case let .typeParam(opened) = kind(of: witness),
              opened.symbol == parameter, let capture = opened.capture, capture.isDeclarationBoundProjection
        else { return false }
        return suppliedIndices.allSatisfy { index in
            guard argumentTypes.indices.contains(index),
                  case let .functionType(callback) = kind(of: argumentTypes[index])
            else { return false }
            // Compare the actual body result with this receiver's capture.
            // Equal upper bounds do not make two captures interchangeable.
            guard callback.params == [witness] else { return false }
            if callback.returnType == witness || callback.returnType == nothingType { return true }
            // A non-null assertion on the input can refine T to T & Any.
            guard case .intersection = kind(of: callback.returnType) else { return false }
            return isSubtype(callback.returnType, witness)
        }
    }

    func checkVarianceViolationInParameters(
        signature: FunctionSignature,
        writeForbiddenSymbols: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID> = [],
        argumentTypes: [TypeID] = [],
        parameterMapping: [Int: Int] = [:]
    ) -> Int? {
        checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: writeForbiddenSymbols,
            nullableWriteSymbols: nullableWriteSymbols, argumentTypes: argumentTypes,
            parameterMapping: parameterMapping, substitution: [:]
        )
    }

    internal func checkVarianceViolationInParameters(
        signature: FunctionSignature,
        writeForbiddenSymbols: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID>,
        argumentTypes: [TypeID],
        parameterMapping: [Int: Int],
        substitution: [TypeVarID: TypeID]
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
            func isForbiddenOccurrence(_ symbol: SymbolID) -> Bool {
                guard typeContainsTypeParam(paramType, symbol: symbol),
                      !unsafeVarianceSymbols.contains(symbol)
                else { return false }
                if case .functionType = kind(of: paramType) {
                    // Read-only callbacks accept the upper approximation.
                    // A write back to T needs the actual captured type.
                    return !canApproximateCapturedUpperBound(
                        in: paramType, parameter: symbol, position: .in
                    ) && !suppliesCapturedCallback(
                        symbol, in: paramType, signature: signature, substitution: substitution,
                        suppliedIndices: suppliedIndices, argumentTypes: argumentTypes
                    )
                }
                return true
            }
            if writeForbiddenSymbols.contains(where: isForbiddenOccurrence),
               !canSupplyProjectedCovariantBottom(
                   parameterType: paramType,
                   forbiddenOccurrences: writeForbiddenSymbols.filter(isForbiddenOccurrence),
                   nullableWriteSymbols: nullableWriteSymbols,
                   argumentTypes: argumentTypes,
                   suppliedIndices: suppliedIndices
               )
            {
                return index
            }
        }
        return nil
    }

    /// A covariant carrier of a capture's lower bound (for example,
    /// Collection<Nothing>) cannot supply an unknown projected element. This
    /// is the nested counterpart of the existing direct-bottom exemption.
    /// Do not approximate invariant or contravariant carriers, or parameters
    /// with unresolved/error evidence: their actual capture still matters.
    private func canSupplyProjectedCovariantBottom(
        parameterType: TypeID,
        forbiddenOccurrences: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID>,
        argumentTypes: [TypeID],
        suppliedIndices: [Int]
    ) -> Bool {
        guard !suppliedIndices.isEmpty else { return false }
        switch kind(of: parameterType) {
        case .classType, .functionType: break
        default: return false
        }
        guard let lowerParameter = concreteProjectedCovariantWriteLowerBound(
            parameterType: parameterType, forbiddenOccurrences: forbiddenOccurrences,
            nullableWriteSymbols: nullableWriteSymbols
        ) else { return false }
        return suppliedIndices.allSatisfy { index in
            guard argumentTypes.indices.contains(index),
                  isConcreteProjectedWriteType(argumentTypes[index])
            else { return false }
            return isSubtype(argumentTypes[index], lowerParameter)
        }
    }

    /// The same concrete lower type used to check a covariant projected
    /// write is its contextual argument constraint. Never approximate a
    /// non-monotone carrier or an unresolved type parameter here.
    func projectedCovariantWriteLowerBound(
        parameterType: TypeID,
        forbiddenOccurrences: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID>
    ) -> TypeID? {
        guard case .classType = kind(of: parameterType) else { return nil }
        return concreteProjectedCovariantWriteLowerBound(
            parameterType: parameterType, forbiddenOccurrences: forbiddenOccurrences,
            nullableWriteSymbols: nullableWriteSymbols
        )
    }

    /// An already typed callable can use the same proven monotone lower
    /// carrier. Contextual argument inference still admits only nominals.
    private func concreteProjectedCovariantWriteLowerBound(
        parameterType: TypeID,
        forbiddenOccurrences: Set<SymbolID>,
        nullableWriteSymbols: Set<SymbolID>
    ) -> TypeID? {
        guard !forbiddenOccurrences.isEmpty,
              forbiddenOccurrences.allSatisfy({
                  canApproximateCapturedUpperBound(in: parameterType, parameter: $0)
              })
        else { return nil }
        let variables = makeTypeVarBySymbol(forbiddenOccurrences.sorted { $0.rawValue < $1.rawValue })
        let lowerBounds = variables.reduce(into: [TypeVarID: TypeID]()) { result, entry in
            result[entry.value] = nullableWriteSymbols.contains(entry.key) ? nullableNothingType : nothingType
        }
        let lowerParameter = substituteTypeParameters(
            in: parameterType, substitution: lowerBounds, typeVarBySymbol: variables
        )
        return isConcreteProjectedWriteType(lowerParameter) ? lowerParameter : nil
    }

    private func isConcreteProjectedWriteType(_ type: TypeID) -> Bool {
        let node = kind(of: type)
        switch node {
        case .error, .typeParam: return false
        default: break
        }
        var concrete = true
        _ = node.mapTypes { child in
            concrete = concrete && isConcreteProjectedWriteType(child)
            return child
        }
        return concrete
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
                if case let .typeParam(parameter) = self.kind(of: concrete), let capture = parameter.capture {
                    return make(.typeParam(TypeParamType(
                        symbol: parameter.symbol, nullability: .nullable,
                        capture: capture, isMarkedNullableCapture: true
                    )))
                }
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
        arg.mapTypes {
            substituteTypeParameters(in: $0, substitution: substitution, typeVarBySymbol: typeVarBySymbol)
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
            nullability: functionType.nullability, receiverDslMarkers: functionType.receiverDslMarkers
        )))
    }
}
