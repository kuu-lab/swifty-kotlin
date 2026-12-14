// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func inferArrayConstructorCall(
        _ id: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)


        let arrayConstructorTarget = arrayConstructorTarget(
            calleeName: calleeName,
            explicitTypeArgs: explicitTypeArgs,
            expectedType: expectedType,
            locals: locals,
            ctx: ctx,
            knownNames: knownNames
        )
        // A visible source-backed top-level function with the same name and applicable
        // arity owns the overload. For one-argument primitive arrays, compare
        // the inferred argument type as well: UByteArray(ByteArray) must not
        // hide the compiler-provided UByteArray(Int) allocation form.
        let sourceBackedArrayConstructors: [(symbol: SymbolID, signature: FunctionSignature)] = if let calleeName {
            ctx.filterByVisibility(ctx.cachedScopeLookup(calleeName)).visible.compactMap { candidate in
                guard let symbol = ctx.cachedSymbol(candidate),
                      symbol.kind == .function,
                      sema.symbols.isSourceBackedSymbol(candidate),
                      // The external allocation declarations exist to make
                      // callable references visible. Direct size-only calls
                      // must keep using the compiler intrinsic below.
                      sema.symbols.externalLinkName(for: candidate) != "kk_array_new_checked",
                      let signature = sema.symbols.functionSignature(for: candidate),
                      signature.receiverType == nil,
                      signature.parameterTypes.count == args.count,
                      !signature.valueParameterIsVararg.contains(true)
                else {
                    return nil
                }
                return (candidate, signature)
            }
        } else {
            []
        }
        let hasSourceBackedArrayConstructor: Bool = {
            if args.count == 1,
               let calleeName,
               knownNames.isArrayLikeName(calleeName),
               !sourceBackedArrayConstructors.isEmpty
            {
                let argumentType = driver.inferExpr(args[0].expr, ctx: ctx, locals: &locals)
                return sourceBackedArrayConstructors.contains { _, signature in
                    guard let parameterType = signature.parameterTypes.first else {
                        return false
                    }
                    return sema.types.isSubtype(argumentType, parameterType)
                }
            }
            return !sourceBackedArrayConstructors.isEmpty
        }()
        if let calleeName,
           let arrayConstructorTarget,
           args.count == 1 || args.count == 2,
           locals[calleeName] == nil,
           !hasSourceBackedArrayConstructor
        {
            var indices: [Int: Int] = [:]
            for (i, argument) in args.enumerated() {
                let parameter = argument.label.map { $0 == knownNames.size ? 0 : ($0 == knownNames.initMember ? 1 : -1) } ?? i
                guard (0...1).contains(parameter), indices[parameter] == nil, !argument.isSpread else {
                    sema.diagnostics.error("KSWIFTK-SEMA-0001", "Invalid array constructor argument.", range: range)
                    return sema.types.errorType
                }
                indices[parameter] = i
            }
            guard let sizeIndex = indices[0], args.count == 1 || indices[1] != nil else {
                sema.diagnostics.error("KSWIFTK-SEMA-0001", "Array constructor requires size and an optional init argument.", range: range)
                return sema.types.errorType
            }
            let initializerIndex = indices[1] ?? 1
            let intType = sema.types.intType
            let arrayName = arrayConstructorTarget.name
            let calleeNameStr = interner.resolve(arrayName)
            if let arraySymbol = sema.symbols.lookup(
                fqName: [interner.intern("kotlin"), arrayName]
            ) {
                driver.helpers.checkOptIn(
                    for: arraySymbol,
                    ctx: ctx,
                    range: range,
                    diagnostics: ctx.sema.diagnostics
                )
            }
            let countType = driver.inferExpr(
                args[sizeIndex].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: intType
            )
            driver.emitSubtypeConstraint(
                left: countType,
                right: intType,
                range: ast.arena.exprRange(args[sizeIndex].expr) ?? range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
            if args.count == 1 {
                sema.bindings.markStdlibSpecialCallExpr(id, kind: .arrayConstructor)
                if calleeNameStr == "Array" {
                    sema.bindings.markCollectionExpr(id)
                }
                let resultType: TypeID = if calleeNameStr == "Array" {
                    makeSyntheticArrayType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        elementType: {
                            if let explicitTypeArg = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs) {
                                explicitTypeArg
                            } else if let kotlinArraySymbol = sema.symbols.lookup(
                                fqName: [interner.intern("kotlin"), interner.intern("Array")]
                            ), let expectedType,
                                      case let .classType(expectedClassType) = sema.types.kind(of: expectedType),
                                      expectedClassType.classSymbol == kotlinArraySymbol,
                                      let firstArg = expectedClassType.args.first
                            {
                                switch firstArg {
                                case let .invariant(type), let .in(type), let .out(type):
                                    type
                                case .star:
                                    sema.types.anyType
                                }
                            } else {
                                sema.types.anyType
                            }
                        }()
                    )
                } else {
                    makeSyntheticPrimitiveArrayType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        arrayName: calleeNameStr
                    )
                }
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            }
            let arrayFQName: [InternedString] = [
                interner.intern("kotlin"),
                interner.intern("Array"),
            ]
            let kotlinArraySymbol = sema.symbols.lookup(fqName: arrayFQName)
            let isKotlinArray = calleeNameStr == "Array"
            let elementReturnType: TypeID
            if isKotlinArray,
               let aliasElementType = arrayConstructorTarget.elementType
            {
                elementReturnType = aliasElementType
            } else if isKotlinArray,
               let explicitTypeArg = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
            {
                elementReturnType = explicitTypeArg
            } else if isKotlinArray,
               let kotlinArraySymbol,
               let expectedType, expectedType != sema.types.errorType,
               case let .classType(expectedClassType) = sema.types.kind(of: expectedType),
               expectedClassType.classSymbol == kotlinArraySymbol,
               let firstArg = expectedClassType.args.first
            {
                switch firstArg {
                case let .invariant(type), let .in(type), let .out(type):
                    elementReturnType = type
                case .star:
                    elementReturnType = sema.types.anyType
                }
            } else if isKotlinArray {
                let lambdaExpected = sema.types.make(.functionType(FunctionType(
                    params: [intType],
                    returnType: sema.types.makeNullable(sema.types.anyType)
                )))
                _ = driver.inferExpr(
                    args[initializerIndex].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: lambdaExpected
                )
                let bodyType: TypeID? = if case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(args[initializerIndex].expr) {
                    sema.bindings.exprTypes[body]
                } else {
                    nil
                }
                let inferred = bodyType ?? sema.types.anyType
                elementReturnType = (inferred != sema.types.errorType) ? inferred : sema.types.anyType
            } else {
                elementReturnType = switch calleeNameStr {
                case "IntArray": sema.types.intType
                case "LongArray": sema.types.longType
                case "ShortArray": sema.types.shortType
                case "ByteArray": sema.types.byteType
                case "UByteArray": sema.types.ubyteType
                case "UShortArray": sema.types.ushortType
                case "UIntArray": sema.types.uintType
                case "DoubleArray": sema.types.make(.primitive(.double, .nonNull))
                case "FloatArray": sema.types.make(.primitive(.float, .nonNull))
                case "BooleanArray": sema.types.booleanType
                case "CharArray": sema.types.make(.primitive(.char, .nonNull))
                default: sema.types.anyType
                }
            }
            let initExpectedType = sema.types.make(.functionType(FunctionType(
                params: [intType],
                returnType: elementReturnType
            )))
            // Always infer the init lambda against `(Int) -> elementReturnType`.
            // Skipping it leaves the lambda's index parameter unbound, so
            // `Array<Int>(3) { it }` lowers with a zero index for every slot.
            _ = driver.inferExpr(
                args[initializerIndex].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: initExpectedType
            )
            sema.bindings.markStdlibSpecialCallExpr(id, kind: .arrayConstructor)
            if calleeNameStr == "Array" {
                sema.bindings.markCollectionExpr(id)
            }
            let resultType: TypeID
            if calleeNameStr == "Array" {
                resultType = makeSyntheticArrayType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: elementReturnType
                )
            } else {
                resultType = makeSyntheticPrimitiveArrayType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    arrayName: calleeNameStr
                )
            }
            sema.bindings.bindExprType(id, type: resultType)
            return resultType
        }
        return nil
    }

    private func arrayConstructorTarget(
        calleeName: InternedString?,
        explicitTypeArgs: [TypeID],
        expectedType: TypeID?,
        locals: LocalBindings,
        ctx: TypeInferenceContext,
        knownNames: KnownCompilerNames
    ) -> (name: InternedString, elementType: TypeID?)? {
        guard let calleeName, locals[calleeName] == nil else { return nil }
        let sema = ctx.sema
        let interner = ctx.interner
        let scopeCandidates = ctx.cachedScopeLookup(calleeName)
        let scopeFirstNamespaces: [String?] = scopeCandidates.map { candidate in
            guard let symbol = ctx.cachedSymbol(candidate), let first = symbol.fqName.first else {
                return nil
            }
            return interner.resolve(first)
        }
        let visibleSymbols = ctx.filterByVisibility(scopeCandidates).visible
        let visibleDeclarationKinds = visibleSymbols.map { candidate -> UInt64 in
            switch ctx.cachedSymbol(candidate)?.kind {
            case .function: 1
            case .constructor: 2
            case .typeAlias: 3
            default: 0
            }
        }
        let candidatePlan = LeanArrayConstructorTargetPlanner.select(
            calleeName: interner.resolve(calleeName),
            scopeFirstNamespaces: scopeFirstNamespaces,
            visibleDeclarationKinds: visibleDeclarationKinds
        )
        switch candidatePlan {
        case .noMatch:
            return nil
        case let .builtin(arrayKind):
            return (arrayKind.internedName(using: knownNames), nil)
        case .aliases:
            break
        }
        guard case let .aliases(aliasIndices) = candidatePlan else { return nil }
        for aliasIndex in aliasIndices {
            guard visibleSymbols.indices.contains(aliasIndex),
                  let aliasSymbol = ctx.cachedSymbol(visibleSymbols[aliasIndex]),
                  aliasSymbol.kind == .typeAlias
            else {
                preconditionFailure("Lean array constructor plan selected a non-alias candidate")
            }
            let alias = visibleSymbols[aliasIndex]
            let typeParameters = sema.symbols.typeAliasTypeParameters(for: alias)
            let aliasTypeArgs: [TypeArg] = if !explicitTypeArgs.isEmpty {
                explicitTypeArgs.enumerated().map { index, type in
                    if type == TypeID.invalid, typeParameters.indices.contains(index) {
                        return .invariant(sema.types.make(.typeParam(TypeParamType(symbol: typeParameters[index]))))
                    }
                    return .invariant(type)
                }
            } else if !typeParameters.isEmpty,
                      let expectedType,
                      case let .classType(expectedClassType) = sema.types.kind(of: expectedType)
            {
                Array(expectedClassType.args.prefix(typeParameters.count))
            } else {
                typeParameters.map { parameter in
                    .invariant(sema.types.make(.typeParam(TypeParamType(symbol: parameter))))
                }
            }
            guard let expanded = driver.helpers.expandTypeAlias(
                alias,
                typeArgs: aliasTypeArgs,
                sema: sema,
                visited: [],
                depth: 0,
                diagnostics: ctx.sema.diagnostics
            ) else {
                continue
            }
            let classType: ClassType? = if case let .classType(classType) = sema.types.kind(of: expanded) {
                classType
            } else {
                nil
            }
            let targetSymbol = classType.flatMap { sema.symbols.symbol($0.classSymbol) }
            let firstArgument: LeanArrayConstructorTargetPlanner.FirstArgument
            let expandedElementType: TypeID?
            if let firstArg = classType?.args.first {
                switch firstArg {
                case .star:
                    firstArgument = .star
                    expandedElementType = nil
                case let .invariant(type), let .in(type), let .out(type):
                    expandedElementType = type
                    if case let .typeParam(typeParameter) = sema.types.kind(of: type) {
                        firstArgument = .value(
                            typeParameterSymbol: UInt64(UInt32(bitPattern: typeParameter.symbol.rawValue))
                        )
                    } else {
                        firstArgument = .value(typeParameterSymbol: nil)
                    }
                }
            } else {
                firstArgument = .none
                expandedElementType = nil
            }
            let aliasPlan = LeanArrayConstructorTargetPlanner.planAlias(
                isClassType: classType != nil,
                isNonNull: classType.map { $0.nullability == .nonNull } ?? false,
                fqName: targetSymbol?.fqName.map(interner.resolve) ?? [],
                symbolName: targetSymbol.map { interner.resolve($0.name) } ?? "",
                firstArgument: firstArgument,
                typeParameterSymbols: typeParameters.map {
                    UInt64(UInt32(bitPattern: $0.rawValue))
                }
            )
            guard let aliasPlan else { continue }
            let elementType: TypeID?
            switch aliasPlan.elementType {
            case .none:
                elementType = nil
            case .any:
                elementType = sema.types.anyType
            case .expanded:
                guard let expandedElementType else {
                    preconditionFailure("Lean array constructor alias plan requires a missing element type")
                }
                elementType = expandedElementType
            }
            return (aliasPlan.arrayKind.internedName(using: knownNames), elementType)
        }
        return nil
    }

    func inferAtomicIntArrayCall(
        _ id: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        calleeName: InternedString?
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if let calleeName,
           (args.count == 1 || args.count == 2),
           calleeName == knownNames.atomicIntArray,
           !hasSourceBackedAtomicArrayFactory(
               calleeName,
               className: "AtomicIntArray",
               argumentCount: args.count,
               ctx: ctx
           ),
           !isShadowedByNonSyntheticSymbol(
               calleeName,
               locals: locals,
               ctx: ctx,
               argumentCount: args.count
           ),
           let arraySymbol = syntheticAtomicArrayClassSymbol(
               calleeName,
               className: "AtomicIntArray",
               ctx: ctx
           )
        {
            let intType = sema.types.intType
            let countType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: intType
            )
            driver.emitSubtypeConstraint(
                left: countType,
                right: intType,
                range: ast.arena.exprRange(args[0].expr) ?? range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
            if args.count == 2 {
                let initExpectedType = sema.types.make(.functionType(FunctionType(
                    params: [intType],
                    returnType: intType
                )))
                _ = driver.inferExpr(
                    args[1].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: initExpectedType
                )
            }
            let resultType = sema.types.make(.classType(ClassType(
                classSymbol: arraySymbol,
                args: [],
                nullability: .nonNull
            )))
            sema.bindings.markStdlibSpecialCallExpr(id, kind: .atomicIntArrayFactory)
            sema.bindings.bindExprType(id, type: resultType)
            return resultType
        }
        return nil
    }

    func inferAtomicLongArrayCall(
        _ id: ExprID,
        args: [CallArgument],
        range: SourceRange,
        ctx: TypeInferenceContext,
        locals: inout LocalBindings,
        calleeName: InternedString?
    ) -> TypeID? {
        let ast = ctx.ast
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        if let calleeName,
           (args.count == 1 || args.count == 2),
           calleeName == knownNames.atomicLongArray,
           !hasSourceBackedAtomicArrayFactory(
               calleeName,
               className: "AtomicLongArray",
               argumentCount: args.count,
               ctx: ctx
           ),
           !isShadowedByNonSyntheticSymbol(
               calleeName,
               locals: locals,
               ctx: ctx,
               argumentCount: args.count
           ),
           let arraySymbol = syntheticAtomicArrayClassSymbol(
               calleeName,
               className: "AtomicLongArray",
               ctx: ctx
           )
        {
            let intType = sema.types.intType
            let longType = sema.types.longType
            let countType = driver.inferExpr(
                args[0].expr,
                ctx: ctx,
                locals: &locals,
                expectedType: intType
            )
            driver.emitSubtypeConstraint(
                left: countType,
                right: intType,
                range: ast.arena.exprRange(args[0].expr) ?? range,
                solver: ConstraintSolver(),
                sema: sema,
                diagnostics: ctx.sema.diagnostics,
                diagnosticCode: "KSWIFTK-SEMA-0473",
                failureMessage: "Argument type mismatch."
            )
            if args.count == 2 {
                let initExpectedType = sema.types.make(.functionType(FunctionType(
                    params: [intType],
                    returnType: longType
                )))
                _ = driver.inferExpr(
                    args[1].expr,
                    ctx: ctx,
                    locals: &locals,
                    expectedType: initExpectedType
                )
            }
            let resultType = sema.types.make(.classType(ClassType(
                classSymbol: arraySymbol,
                args: [],
                nullability: .nonNull
            )))
            sema.bindings.markStdlibSpecialCallExpr(id, kind: .atomicLongArrayFactory)
            sema.bindings.bindExprType(id, type: resultType)
            return resultType
        }
        return nil
    }
}
