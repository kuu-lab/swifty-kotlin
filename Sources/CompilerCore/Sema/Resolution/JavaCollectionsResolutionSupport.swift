extension SemaModule {
    func overloadBundledMemberExists(_ key: BundledMemberKey) -> Bool {
        let present = bundledIndex.contains(key)
        symbols.recordOverloadBundledMemberRead(key, present: present)
        return present
    }
}

extension OverloadResolver {
    func javaCheckedListCall(
        _ call: CallExpr, symbol: SemanticSymbol, signature: FunctionSignature, ctx: SemaModule
    ) -> CallExpr {
        guard let interner = ctx.interner,
              symbol.fqName == KnownCompilerNames(interner: interner).javaUtilCollectionsCheckedListFQName,
              ctx.overloadBundledMemberExists(BundledMemberKey(ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 2)),
              signature.parameterTypes.count == 2, call.args.count == 2,
              case let .classType(parameter) = ctx.types.kind(of: signature.parameterTypes[0]),
              let mutableList = ctx.symbols.lookup(fqName: ["kotlin", "collections", "MutableList"].map(interner.intern)),
              parameter.classSymbol == mutableList,
              let list = ctx.symbols.lookup(fqName: ["kotlin", "collections", "List"].map(interner.intern))
        else { return call }
        let originalType = call.args[0].type
        var nodes = [originalType]
        var positions = [originalType: 0]
        var offset = 0
        var input: [UInt64] = [0]
        while offset < nodes.count {
            let current = nodes[offset]
            offset += 1
            let children: [TypeID]
            switch ctx.types.kind(of: current) {
            case let .typeParam(parameter):
                children = parameter.capture.map { [$0.upper] }
                    ?? ctx.symbols.typeParameterUpperBounds(for: parameter.symbol)
            case let .intersection(parts):
                children = parts
            default:
                children = []
            }
            input.append(UInt64(children.count))
            for child in children {
                if let position = positions[child] {
                    input.append(UInt64(position))
                } else {
                    let position = nodes.count
                    positions[child] = position
                    nodes.append(child)
                    input.append(UInt64(position))
                }
            }
        }
        input[0] = UInt64(nodes.count)
        let arguments = LeanParser.javaCheckedListArguments(input) { index in
            guard case let .classType(argument) = ctx.types.kind(of: nodes[index]) else { return nil }
            return ctx.types.liftedNominalSupertypeArgs(from: argument, to: list)
        }
        guard let arguments else { return call }
        let mapped = ctx.types.make(.classType(ClassType(
            classSymbol: mutableList, args: arguments, nullability: ctx.types.nullability(of: originalType)
        )))
        return call.replacingArgumentTypes([0: mapped])
    }
}

extension OverloadResolver {
    func javaCollectionsMapArgument(
        fqName: [InternedString], signature: FunctionSignature, call: CallExpr, ctx: SemaModule
    ) -> (compatible: Bool, replacement: TypeID?) {
        guard signature.parameterTypes.count == 1,
              case let .classType(parameter) = ctx.types.kind(of: signature.parameterTypes[0]),
              parameter.args.count == 2,
              case let .out(value) = parameter.args[1],
              case .primitive(.boolean, .platformType) = ctx.types.kind(of: value),
              let interner = ctx.interner,
              fqName == KnownCompilerNames(interner: interner).javaUtilCollectionsNewSetFromMapFQName
        else { return (true, nil) }
        guard call.args.count == 1 else { return (false, nil) }
        let argumentType = call.args[0].type
        if case .nothing = ctx.types.kind(of: argumentType) { return (true, nil) }
        var pending = [argumentType]
        var visited: Set<TypeID> = []
        while let current = pending.popLast() {
            guard visited.insert(current).inserted else { continue }
            switch ctx.types.kind(of: current) {
            case let .typeParam(typeParameter):
                if let capture = typeParameter.capture {
                    pending.append(capture.upper)
                } else {
                    pending.append(contentsOf: ctx.symbols.typeParameterUpperBounds(for: typeParameter.symbol))
                }
            case let .intersection(parts):
                pending.append(contentsOf: parts)
            case let .classType(argument):
                guard let mapArgs = ctx.types.liftedNominalSupertypeArgs(
                    from: argument.classSymbol, childArgs: argument.args, to: parameter.classSymbol
                ), mapArgs.count == 2 else { continue }
                let mapValue: TypeID
                switch mapArgs[1] {
                case let .invariant(type), let .out(type): mapValue = type
                case .in, .star: continue
                }
                // Do not approximate a Boolean-bounded value parameter: Java
                // rejects it, even though Boolean and Boolean? are both valid.
                guard case .primitive(.boolean, _) = ctx.types.kind(of: mapValue) else { continue }
                if case let .invariant(key) = mapArgs[0] {
                    if !call.explicitTypeArgs.isEmpty,
                       case let .typeParam(typeParameter) = ctx.types.kind(of: key), typeParameter.capture != nil {
                        return (false, nil)
                    }
                    return (true, nil)
                }
                guard call.explicitTypeArgs.isEmpty,
                      let keyParameter = ctx.types.nominalTypeParameterSymbols(for: parameter.classSymbol).first
                else { return (false, nil) }
                let lower: TypeID
                let upper: TypeID
                let writeForbidden: Bool
                switch mapArgs[0] {
                case let .out(type):
                    (lower, upper) = (ctx.types.nothingType, type)
                    writeForbidden = true
                case let .in(type):
                    (lower, upper) = (type, ctx.types.nullableAnyType)
                    writeForbidden = false
                case .star:
                    (lower, upper) = (ctx.types.nothingType, ctx.types.nullableAnyType)
                    writeForbidden = true
                case .invariant: return (true, nil)
                }
                let key = ctx.types.makeCapturedType(
                    parameter: keyParameter,
                    lower: lower,
                    upper: upper,
                    writeForbidden: writeForbidden
                )
                return (true, ctx.types.make(.classType(ClassType(
                    classSymbol: parameter.classSymbol, args: [.invariant(key), mapArgs[1]],
                    nullability: ctx.types.nullability(of: argumentType)
                ))))
            default: continue
            }
        }
        return (false, nil)
    }
}

extension OverloadResolver {
    func warnJavaCollectionsNullableArguments(
        _ call: CallExpr, expectedType: TypeID?, chosen: SymbolID, ctx: SemaModule
    ) {
        guard let expectedType, case let .classType(expected) = ctx.types.kind(of: expectedType),
              let symbol = ctx.symbols.symbol(chosen),
              let signature = ctx.symbols.functionSignature(for: chosen),
              isJavaCollectionsPlatformSignature(symbol.fqName, signature: signature, ctx: ctx)
        else { return }
        var arguments: [UInt8] = []
        for (explicit, expected) in zip(call.explicitTypeArgs, expected.args) {
            let (projection, expectedType) = javaCollectionsProjectionParts(expected)
            arguments.append(javaCollectionsNullabilityTag(ctx.types.nullability(of: explicit)))
            arguments.append(projection.rawValue)
            arguments.append(javaCollectionsNullabilityTag(expectedType.map(ctx.types.nullability(of:))))
        }
        guard let result = LeanParser.runScan(JavaCollectionsWarningInput(
            arguments: arguments,
            explicitCount: UInt64(call.explicitTypeArgs.count),
            expectedCount: UInt64(expected.args.count)
        )) else {
            preconditionFailure("Lean Java Collections warning policy is unavailable")
        }
        guard result.shouldWarn else { return }
        ctx.diagnostics.warning(
            "KSWIFTK-SEMA-0431",
            "Java type mismatch: a nullable type argument is used where a non-null collection element is expected.",
            range: call.range
        )
    }

    /// Kotlin/JVM 2.3.10 keeps these Java mapped arguments flexible even
    /// when a caller explicitly supplies a nullable type argument.
    func javaCollectionsCall(
        _ call: CallExpr, fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> CallExpr {
        guard isJavaCollectionsPlatformSignature(fqName, signature: signature, ctx: ctx) else { return call }
        return CallExpr(
            range: call.range, calleeName: call.calleeName, args: call.args,
            explicitTypeArgs: call.explicitTypeArgs.map { javaCollectionsFlexibleArgument($0, types: ctx.types) },
            dispatchReceiverTypes: call.dispatchReceiverTypes,
            elvisLhsExpectedTypeHint: call.elvisLhsExpectedTypeHint,
            elvisRhsCallResultTypeHint: call.elvisRhsCallResultTypeHint,
            isOperatorCall: call.isOperatorCall
        )
    }

    func javaCollectionsSubstitution(
        _ substitution: [TypeVarID: TypeID], fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> [TypeVarID: TypeID] {
        guard isJavaCollectionsPlatformSignature(fqName, signature: signature, ctx: ctx) else { return substitution }
        return substitution.mapValues { javaCollectionsFlexibleArgument($0, types: ctx.types) }
    }

    private static let javaCollectionsFlex = JavaCollectionsFlexScalar(resolve: LeanParser.resolveFeatureSymbol)

    private func javaCollectionsFlexibleArgument(_ type: TypeID, types: TypeSystem) -> TypeID {
        let captured = if case let .typeParam(parameter) = types.kind(of: type) {
            parameter.capture != nil
        } else {
            false
        }
        guard let result = Self.javaCollectionsFlex?.call(JavaCollectionsFlexInput(
            nullability: javaCollectionsNullabilityTag(types.nullability(of: type)),
            captured: captured
        )) else {
            preconditionFailure("Lean Java Collections argument policy is unavailable")
        }
        return result.shouldFlex ? types.withNullability(.platformType, for: type) : type
    }

    private func isJavaCollectionsPlatformSignature(
        _ fqName: [InternedString], signature: FunctionSignature, ctx: SemaModule
    ) -> Bool {
        guard fqName.count == 4, let interner = ctx.interner,
              fqName.starts(with: KnownCompilerNames(interner: interner).javaUtilCollectionsPackageFQName),
              case let .classType(result) = ctx.types.kind(of: signature.returnType)
        else { return false }
        var methodAndArguments = Array(interner.resolve(fqName[3]).utf8)
        let methodLength = methodAndArguments.count
        for argument in result.args {
            let (projection, type) = javaCollectionsProjectionParts(argument)
            let parameterNullability: Nullability? = if let type, case let .typeParam(parameter) = ctx.types.kind(of: type) {
                parameter.nullability
            } else {
                nil
            }
            methodAndArguments.append(projection.rawValue)
            methodAndArguments.append(javaCollectionsNullabilityTag(parameterNullability))
        }
        guard let decision = LeanParser.runScan(JavaCollectionsSignatureInput(
            methodAndArguments: methodAndArguments, methodLength: UInt64(methodLength)
        )) else {
            preconditionFailure("Lean Java Collections signature policy is unavailable")
        }
        return decision.isPlatform
    }

    private enum JavaCollectionsProjection: UInt8 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
    }

    private func javaCollectionsProjectionParts(_ argument: TypeArg) -> (JavaCollectionsProjection, TypeID?) {
        switch argument {
        case let .invariant(type): (.invariant, type)
        case let .out(type): (.out, type)
        case let .in(type): (.in, type)
        case .star: (.star, nil)
        }
    }

    private func javaCollectionsNullabilityTag(_ nullability: Nullability?) -> UInt8 {
        switch nullability {
        case .some(.nonNull): 0
        case .some(.nullable): 1
        case .some(.platformType): 2
        case .none: 3
        }
    }
}
