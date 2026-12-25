// swiftlint:disable file_length function_body_length cyclomatic_complexity

extension CallTypeChecker {
    func inferSourceBackedCollectionFactoryCall(
        _ id: ExprID,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        locals: LocalBindings,
        expectedType: TypeID?,
        explicitTypeArgs: [TypeID],
        calleeName: InternedString?,
        candidates: [SymbolID],
        argTypes: [TypeID]
    ) -> TypeID? {
        let sema = ctx.sema
        let interner = ctx.interner
        let knownNames = KnownCompilerNames(interner: interner)

        func sourceBackedCollectionFactoryType(
            name: InternedString,
            arity: Int
        ) -> (type: TypeID, typeArgs: [TypeID])? {
            func typeArgs(from type: TypeID) -> [TypeID] {
                guard case let .classType(classType) = sema.types.kind(of: type) else {
                    return []
                }
                return classType.args.map { arg in
                    switch arg {
                    case let .invariant(type), let .in(type), let .out(type):
                        type
                    case .star:
                        sema.types.anyType
                    }
                }
            }

            func expectedCollectionType(withArity arity: Int) -> TypeID? {
                guard let expectedType,
                      expectedType != sema.types.errorType,
                      case let .classType(expectedClassType) = sema.types.kind(of: expectedType),
                      expectedClassType.args.count >= arity
                else {
                    return nil
                }
                return sema.types.makeNonNullable(expectedType)
            }

            func producedFactoryReturnType(elements: [TypeID]) -> TypeID? {
                guard let first = elements.first else { return nil }
                let second = elements.count > 1 ? elements[1] : elements[0]
                switch name {
                case knownNames.emptyListFn, knownNames.listOf, knownNames.listOfNotNull:
                    return makeSyntheticListType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.mutableListOf:
                    return makeSyntheticMutableListType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.arrayListOf:
                    return makeSyntheticListConstructorType(
                        name: "ArrayList", symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.emptySet, knownNames.setOf, knownNames.setOfNotNull:
                    return makeSyntheticSetType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.mutableSetOf:
                    return makeSyntheticMutableSetType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.hashSetOf:
                    return makeSyntheticHashSetType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.linkedSetOf:
                    return makeSyntheticLinkedHashSetType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, elementType: first
                    )
                case knownNames.emptyMap, knownNames.mapOf:
                    return makeSyntheticMapType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, keyType: first, valueType: second
                    )
                case knownNames.mutableMapOf:
                    return makeSyntheticMutableMapType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, keyType: first, valueType: second
                    )
                case knownNames.hashMapOf:
                    return makeSourceBackedHashMapType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, keyType: first, valueType: second
                    )
                case knownNames.linkedMapOf:
                    return makeSourceBackedLinkedHashMapType(
                        symbols: sema.symbols, types: sema.types,
                        interner: interner, keyType: first, valueType: second
                    )
                default:
                    return nil
                }
            }

            // A generic expected type supplies element hints; it does not
            // change the factory declaration's nominal return type.
            func canAdoptExpectedFactoryType(_ expected: TypeID) -> Bool {
                guard let produced = producedFactoryReturnType(elements: typeArgs(from: expected)) else {
                    return false
                }
                return sema.types.isSubtype(produced, expected)
            }

            func expectedTypeProvidesConcreteElementTypes(arity: Int) -> Bool {
                guard let expected = expectedCollectionType(withArity: arity),
                      case let .classType(expectedClass) = sema.types.kind(of: expected)
                else { return false }
                var elements: [TypeID] = []
                for argument in expectedClass.args.prefix(arity) {
                    let element: TypeID
                    switch argument {
                    case let .invariant(type), let .out(type), let .in(type):
                        element = type
                    case .star:
                        return false
                    }
                    if case let .typeParam(parameter) = sema.types.kind(of: element),
                       parameter.capture != nil
                    {
                        return false
                    }
                    elements.append(element)
                }
                guard let produced = producedFactoryReturnType(elements: elements) else {
                    return false
                }
                return sema.types.isSubtype(produced, expected)
                    || sema.types.isSubtype(expected, produced)
            }

            if ctx.collectionFactoryInferenceRequiredForEqualityOperand == id,
               args.isEmpty, explicitTypeArgs.isEmpty,
               expectedCollectionType(withArity: arity) == nil
            {
                return nil
            }

            // A bare `listOf()`/`emptyList()`/`setOf()`/`mapOf()`-family call
            // supplies no argument or explicit-type-argument evidence, so the
            // expected type is the only remaining source of inference.
            // kotlinc rejects the call when that type cannot pin every factory
            // type parameter ("cannot infer type for type parameter 'T'"),
            // so report the same inference failure. An argument position whose
            // candidates never produced a usable expected type still keeps the
            // Nothing-shaped result silently: the enclosing call's chosen
            // parameter can pin the factory through joint inference the way
            // `this(emptyList())`, `xs.addAll(emptyList())`, or
            // `list + emptyList()` require (KUU-4002).
            /// An argument position only defers when the propagated expected
            /// type offers no concrete evidence at all: either none was
            /// computed, or every argument position is still a bare type
            /// parameter the enclosing call binds elsewhere —
            /// `xs.addAll(emptyList())` sees `Collection<E>` while the
            /// `MutableList<Int>` receiver supplies `E` (KUU-4002). A star
            /// projection is an explicit *absence* of evidence, not a hole
            /// the call will fill, so `Collection<*>` still reports.
            let suppressesUninferredArgument: Bool = {
                guard ctx.callArgumentExprBeingInferred == id else { return false }
                guard let expectedType, expectedType != sema.types.errorType else {
                    return true
                }
                guard case let .classType(expectedClass) = sema.types.kind(of: expectedType),
                      !expectedClass.args.isEmpty
                else {
                    return false
                }
                return expectedClass.args.allSatisfy { argument in
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        if case .typeParam = sema.types.kind(of: inner) { return true }
                        return false
                    case .star:
                        return false
                    }
                }
            }()
            if args.isEmpty, explicitTypeArgs.isEmpty,
               !expectedTypeProvidesConcreteElementTypes(arity: arity),
               !suppressesUninferredArgument,
               let callRange = ctx.ast.arena.exprRange(id)
            {
                sema.diagnostics.error(
                    "KSWIFTK-SEMA-INFER",
                    "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type.",
                    range: callRange
                )
            }

            func isMutableCollection(_ type: TypeID) -> Bool {
                guard case let .classType(classType) = sema.types.kind(of: type),
                      let symbol = sema.symbols.symbol(classType.classSymbol)
                else {
                    return false
                }
                let symName = interner.resolve(symbol.name)
                return symName.hasPrefix("Mutable")
                    || symbol.name == knownNames.arrayList
                    || symbol.name == knownNames.hashSet
                    || symbol.name == knownNames.linkedHashSet
                    || symbol.name == knownNames.hashMap
                    || symbol.name == knownNames.linkedHashMap
            }

            switch name {
            case knownNames.emptyListFn, knownNames.listOf, knownNames.listOfNotNull, knownNames.mutableListOf, knownNames.arrayListOf:
                let expectedType = expectedCollectionType(withArity: 1)
                if let expectedType, explicitTypeArgs.isEmpty {
                    let isImmutable = name == knownNames.emptyListFn || name == knownNames.listOf || name == knownNames.listOfNotNull
                    if isImmutable && !isMutableCollection(expectedType),
                       canAdoptExpectedFactoryType(expectedType)
                    {
                        return (expectedType, typeArgs(from: expectedType))
                    }
                }
                let elementTypes = name == knownNames.listOfNotNull
                    ? zip(args, argTypes).compactMap { argument, type -> TypeID? in
                        let elementType = argument.isSpread
                            ? driver.helpers.arrayElementType(for: type, sema: sema, interner: interner)
                            : type
                        guard let elementType else { return nil }
                        return elementType == sema.types.nullableNothingType
                            ? nil : sema.types.makeNonNullable(elementType)
                    }
                    : zip(args, argTypes).compactMap { argument, type in
                        argument.isSpread
                            ? driver.helpers.arrayElementType(for: type, sema: sema, interner: interner)
                            : type
                    }
                let contextualElementType = expectedType.flatMap { typeArgs(from: $0).first }
                let explicitElementType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                let integerConstantArguments = args.indices.filter { index in
                    guard !args[index].isSpread else { return false }
                    let literal = integerLiteralValues(args[index].expr, ast: ctx.ast)
                    return literal.signed != nil || literal.unsigned != nil
                }
                let nonLiteralElementTypes = zip(args, argTypes).compactMap { argument, type -> TypeID? in
                    guard !argument.isSpread else { return nil }
                    let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                    guard literal.signed == nil, literal.unsigned == nil else { return nil }
                    if name == knownNames.listOfNotNull, type == sema.types.nullableNothingType {
                        return nil
                    }
                    return name == knownNames.listOfNotNull ? sema.types.makeNonNullable(type) : type
                }
                let contextualIntegerType = explicitElementType
                    ?? (nonLiteralElementTypes.isEmpty ? nil : sema.types.lub(nonLiteralElementTypes))
                let canContextualizeIntegerConstants = !args.contains(where: \.isSpread)
                    && !integerConstantArguments.isEmpty
                    && contextualIntegerType.map { targetType in
                        integerConstantArguments.allSatisfy { index in
                            integerLiteralFitsParameter(args[index].expr, parameterType: targetType, ctx: ctx)
                        }
                    } == true
                let fallbackElementType = elementTypes.isEmpty
                    ? contextualElementType ?? sema.types.nothingType
                    : sema.types.lub(elementTypes)
                let inferredElementType = canContextualizeIntegerConstants
                    ? contextualIntegerType ?? fallbackElementType
                    : fallbackElementType

                func collectionType(elementType: TypeID) -> TypeID {
                    if name == knownNames.arrayListOf {
                        makeSyntheticListConstructorType(
                            name: "ArrayList",
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    } else if name == knownNames.mutableListOf {
                        makeSyntheticMutableListType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    } else {
                        makeSyntheticListType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    }
                }

                var elementType = explicitElementType ?? inferredElementType
                var resultType = collectionType(elementType: elementType)
                if explicitElementType == nil, !elementTypes.isEmpty,
                   let expectedType, let contextualElementType,
                   !sema.types.isSubtype(resultType, expectedType),
                   elementTypes.allSatisfy({ sema.types.isSubtype($0, contextualElementType) })
                {
                    let contextualResultType = collectionType(elementType: contextualElementType)
                    if sema.types.isSubtype(contextualResultType, expectedType) {
                        elementType = contextualElementType
                        resultType = contextualResultType
                    }
                }
                return (resultType, [elementType])

            case knownNames.emptySet, knownNames.setOf, knownNames.setOfNotNull, knownNames.mutableSetOf, knownNames.hashSetOf, knownNames.linkedSetOf:
                let expectedType = expectedCollectionType(withArity: 1)
                func collectionType(elementType: TypeID) -> TypeID {
                    if name == knownNames.linkedSetOf {
                        makeSyntheticLinkedHashSetType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    } else if name == knownNames.hashSetOf {
                        makeSyntheticHashSetType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    } else if name == knownNames.mutableSetOf {
                        makeSyntheticMutableSetType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    } else {
                        makeSyntheticSetType(
                            symbols: sema.symbols,
                            types: sema.types,
                            interner: interner,
                            elementType: elementType
                        )
                    }
                }
                if let expectedType, explicitTypeArgs.isEmpty {
                    let expectedElementType = typeArgs(from: expectedType).first
                    if let expectedElementType,
                       sema.types.isSubtype(collectionType(elementType: expectedElementType), expectedType)
                    {
                        return (expectedType, typeArgs(from: expectedType))
                    }
                }
                let elementTypes = name == knownNames.setOfNotNull
                    ? argTypes.compactMap { type -> TypeID? in
                        type == sema.types.nullableNothingType ? nil : sema.types.makeNonNullable(type)
                    }
                    : argTypes
                let explicitElementType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                let integerConstantArguments = args.indices.filter { index in
                    guard !args[index].isSpread else { return false }
                    let literal = integerLiteralValues(args[index].expr, ast: ctx.ast)
                    return literal.signed != nil || literal.unsigned != nil
                }
                let nonLiteralElementTypes = zip(args, argTypes).compactMap { argument, type -> TypeID? in
                    guard !argument.isSpread else { return nil }
                    let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                    guard literal.signed == nil, literal.unsigned == nil else { return nil }
                    if name == knownNames.setOfNotNull, type == sema.types.nullableNothingType {
                        return nil
                    }
                    return name == knownNames.setOfNotNull ? sema.types.makeNonNullable(type) : type
                }
                let contextualIntegerType = explicitElementType
                    ?? (nonLiteralElementTypes.isEmpty ? nil : sema.types.lub(nonLiteralElementTypes))
                let canContextualizeIntegerConstants = !args.contains(where: \.isSpread)
                    && !integerConstantArguments.isEmpty
                    && contextualIntegerType.map { targetType in
                        integerConstantArguments.allSatisfy { index in
                            integerLiteralFitsParameter(args[index].expr, parameterType: targetType, ctx: ctx)
                        }
                    } == true
                let fallbackElementType = elementTypes.isEmpty
                    ? sema.types.nothingType : sema.types.lub(elementTypes)
                let inferredElementType = canContextualizeIntegerConstants
                    ? contextualIntegerType ?? fallbackElementType
                    : fallbackElementType
                let elementType = explicitElementType ?? inferredElementType
                return (collectionType(elementType: elementType), [elementType])

            case knownNames.emptyMap, knownNames.mapOf, knownNames.mutableMapOf, knownNames.hashMapOf, knownNames.linkedMapOf:
                let expectedType = expectedCollectionType(withArity: 2)
                if let expectedType, explicitTypeArgs.isEmpty {
                    let isImmutable = name == knownNames.emptyMap || name == knownNames.mapOf
                    if !(isImmutable && isMutableCollection(expectedType)),
                       canAdoptExpectedFactoryType(expectedType)
                    {
                        return (expectedType, typeArgs(from: expectedType))
                    }
                }
                let pairTypes = zip(args, argTypes).map { argument, type in
                    argument.isSpread
                        ? (driver.helpers.arrayElementType(for: type, sema: sema, interner: interner)
                            ?? sema.types.errorType)
                        : type
                }
                let inferred = inferSyntheticMapKeyValueTypes(from: pairTypes, ctx: ctx)
                let keyType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                    ?? inferred?.keyType
                    ?? sema.types.nothingType
                let valueType = resolvedExplicitTypeArgument(at: 1, in: explicitTypeArgs)
                    ?? inferred?.valueType
                    ?? sema.types.nothingType
                let resultType: TypeID
                if name == knownNames.mapOf || name == knownNames.emptyMap {
                    resultType = makeSyntheticMapType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        keyType: keyType,
                        valueType: valueType
                    )
                } else if name == knownNames.linkedMapOf {
                    resultType = makeSourceBackedLinkedHashMapType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        keyType: keyType,
                        valueType: valueType
                    )
                } else {
                    resultType = makeSyntheticMutableMapType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        keyType: keyType,
                        valueType: valueType
                    )
                }
                return (resultType, [keyType, valueType])

            default:
                return nil
            }
        }

        func isKotlinCollectionsFactorySymbol(_ symbol: SemanticSymbol, named name: InternedString) -> Bool {
            guard symbol.kind == .function,
                  symbol.name == name,
                  symbol.fqName.count >= 3
            else {
                return false
            }
            return symbol.fqName[0] == knownNames.kotlin
                && symbol.fqName[1] == knownNames.collections
        }

        func hasNonStdlibCollectionFactoryShadow(
            _ name: InternedString,
            locals: LocalBindings,
            ctx: TypeInferenceContext
        ) -> Bool {
            if locals[name] != nil {
                return true
            }
            return ctx.cachedScopeLookup(name).contains { candidate in
                guard let symbol = ctx.cachedSymbol(candidate),
                      !symbol.flags.contains(.synthetic)
                else {
                    return false
                }
                return !isKotlinCollectionsFactorySymbol(symbol, named: name)
            }
        }

        if let calleeName {
            let resolvedName = interner.resolve(calleeName)
            let factoryTypeArity: Int? = switch calleeName {
            case knownNames.emptyListFn, knownNames.listOf, knownNames.listOfNotNull, knownNames.mutableListOf, knownNames.arrayListOf,
                 knownNames.emptySet, knownNames.setOf, knownNames.setOfNotNull, knownNames.mutableSetOf, knownNames.hashSetOf, knownNames.linkedSetOf:
                1
            case knownNames.emptyMap, knownNames.mapOf:
                2
            case knownNames.mutableMapOf, knownNames.hashMapOf, knownNames.linkedMapOf:
                // With inputs and no expected-type inference to rescue, use
                // the actual Pair constraints and declared factory result.
                // A nominal HashMap result must not be inferred as MutableMap.
                args.isEmpty || expectedType != nil ? 2 : nil
            default:
                nil
            }
            // An explicit type argument must satisfy the declaration's
            // arity, bounds and every actual argument constraint. The
            // synthetic result constructor would otherwise accept
            // setOf<String>(1) and silently discard extra type arguments.
            // Ordinary resolution also contextualizes integer literals using
            // the selected substituted parameter type.
            if factoryTypeArity != nil, !explicitTypeArgs.isEmpty {
                return nil
            }
            // listOf must use the declaration's argument and result constraints,
            // including explicit type arguments and spread arrays. Assigning the
            // expected result directly would accept List<String> = listOf(1).
            // mapOf also needs regular resolution to select its fixed/vararg
            // overloads for non-empty calls.
            // JVM factories retain their declared overload, vararg, and type constraints.
            if !sema.requiresResolvedLibraryCalls, !(calleeName == knownNames.listOf && !args.isEmpty), !(calleeName == knownNames.mapOf && !args.isEmpty),
               let factoryTypeArity,
               !hasNonStdlibCollectionFactoryShadow(calleeName, locals: locals, ctx: ctx),
               // Named arguments require the declared parameter mapping and
               // array-valued vararg constraints, not an assumed slot zero.
               !args.contains(where: { $0.label != nil }),
               let chosen = candidates.first(where: { candidate in
                   guard let symbol = ctx.cachedSymbol(candidate),
                         isKotlinCollectionsFactorySymbol(symbol, named: calleeName)
                   else {
                       return false
                   }
                   if calleeName == knownNames.listOfNotNull {
                       let isVararg = sema.symbols.functionSignature(for: candidate)?
                           .valueParameterIsVararg.first ?? false
                       return isVararg == (args.count != 1 || args.contains(where: \.isSpread))
                   }
                   return args.isEmpty || (sema.symbols.functionSignature(for: candidate)?.parameterTypes.isEmpty == false)
               }),
               let sourceBackedFactory = sourceBackedCollectionFactoryType(name: calleeName, arity: factoryTypeArity)
            {
                // A superclass hint can contextualize listOf(1) as List<String>.
                // Check actual inputs before the fast path adopts that type;
                // incompatible inputs must go through ordinary diagnostics and
                // allow the enclosing speculative hint to be discarded.
                if ctx.validatesLiftedHintCollectionArguments, expectedType != nil, !args.isEmpty {
                    let callArgs = zip(args, argTypes).map { argument, type in
                        let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                        return CallArg(
                            label: argument.label, isSpread: argument.isSpread, type: type,
                            signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned,
                            isTrailingLambda: argument.isTrailingLambda
                        )
                    }
                    guard let range = ctx.ast.arena.exprRange(id),
                          !ctx.resolver.probeCall(
                              candidates: [chosen],
                              call: CallExpr(
                                  range: range, calleeName: calleeName, args: callArgs,
                                  explicitTypeArgs: explicitTypeArgs
                              ),
                              expectedType: expectedType, ctx: sema
                          ).viableCandidates.isEmpty
                    else { return nil }
                }
                // KUU-3789: the same integer-literal rebinding the set
                // factories already get. `mutableListOf<Long>(1)` resolves
                // T=Long only for the result type here; without re-inferring
                // the literal against that element type it stays Int, the
                // lowering boxes it with kk_box_int, and a later Long unbox
                // reads the wrong box.
                if [knownNames.emptyListFn, knownNames.listOf, knownNames.listOfNotNull, knownNames.mutableListOf, knownNames.arrayListOf,
                    knownNames.emptySet, knownNames.setOf, knownNames.setOfNotNull, knownNames.mutableSetOf, knownNames.hashSetOf, knownNames.linkedSetOf]
                    .contains(calleeName),
                   let elementType = sourceBackedFactory.typeArgs.first
                {
                    var contextualizedLocals = locals
                    for argument in args where !argument.isSpread {
                        let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                        guard literal.signed != nil || literal.unsigned != nil,
                              integerLiteralFitsParameter(argument.expr, parameterType: elementType, ctx: ctx)
                        else { continue }
                        _ = driver.inferExpr(
                            argument.expr,
                            ctx: ctx,
                            locals: &contextualizedLocals,
                            expectedType: elementType
                        )
                    }
                }
                // The expected type is a hint, not evidence that the
                // factory actually produces it. Validate adopted results
                // using ordinary overload resolution after the existing
                // integer-literal contextualization (e.g. Set<Long>).
                // A viable candidate alone is insufficient: its inferred
                // return may still be Set<Int> rather than Set<String>.
                if let expectedType, !args.isEmpty,
                   sourceBackedFactory.type == sema.types.makeNonNullable(expectedType)
                {
                    let callArgs = zip(args, argTypes).map { argument, type in
                        let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                        return CallArg(
                            label: argument.label, isSpread: argument.isSpread,
                            type: sema.bindings.exprType(for: argument.expr) ?? type,
                            signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned,
                            isTrailingLambda: argument.isTrailingLambda
                        )
                    }
                    let factoryCandidates = candidates.filter { candidate in
                        guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                        return isKotlinCollectionsFactorySymbol(symbol, named: calleeName)
                    }
                    guard let range = ctx.ast.arena.exprRange(id) else { return nil }
                    let resolved = ctx.resolver.resolveCall(
                        candidates: factoryCandidates,
                        call: CallExpr(
                            range: range, calleeName: calleeName, args: callArgs,
                            explicitTypeArgs: explicitTypeArgs
                        ),
                        expectedType: expectedType, ctx: sema
                    )
                    guard let selected = resolved.chosenCallee,
                          resolved.diagnostic == nil,
                          let signature = sema.symbols.functionSignature(for: selected)
                    else { return nil }
                    let actualResult = sema.types.substituteTypeParameters(
                        in: signature.returnType,
                        substitution: resolved.substitutedTypeArguments,
                        typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                    )
                    guard sema.types.isSubtype(actualResult, expectedType) else { return nil }
                }
                sema.bindings.bindCall(
                    id,
                    binding: CallBinding(
                        chosenCallee: chosen,
                        substitutedTypeArguments: sourceBackedFactory.typeArgs,
                        parameterMapping: Dictionary(uniqueKeysWithValues: args.indices.map { ($0, 0) })
                    )
                )
                sema.bindings.bindCallableTarget(id, target: .symbol(chosen))
                sema.bindings.markCollectionExpr(id)
                sema.bindings.bindExprType(id, type: sourceBackedFactory.type)
                return sourceBackedFactory.type
            }

            guard [knownNames.arrayList, knownNames.hashSet, knownNames.linkedHashSet, knownNames.hashMap, knownNames.linkedHashMap].contains(calleeName) else {
                return nil
            }
            let collectionFQName = [knownNames.kotlin, knownNames.collections, calleeName]
            let hasNonStdlibClassifier = ctx.scope.lookupClassifier(calleeName, matching: { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                switch symbol.kind {
                case .class, .interface, .enumClass, .annotationClass, .object, .typeAlias: return true
                default: return false
                }
            }).contains { ctx.cachedSymbol($0)?.fqName != collectionFQName }
            if locals[calleeName] != nil || hasNonStdlibClassifier || candidates.contains(where: { candidate in
                guard let symbol = ctx.cachedSymbol(candidate) else { return false }
                let declarationFQName = symbol.kind == .constructor
                    ? Array(symbol.fqName.dropLast()) : symbol.fqName
                return declarationFQName != collectionFQName
            }) {
                return nil
            }
            // KUU-4448: the synthetic result typing below bypasses constructor
            // overload resolution, so calls with mismatched arity or argument
            // types would be silently accepted as empty collections. Probe the
            // collected candidates the way ordinary resolution does; when none
            // is viable, decline the shortcut so normal resolution reports the
            // mismatch. A `KSWIFTK-SEMA-INFER` failure still means some
            // constructor accepted the arguments — only its type variables
            // stayed unresolved, which the synthetic typing below supplies
            // itself (e.g. `ArrayList()` inside a generic bound).
            if let callRange = ctx.ast.arena.exprRange(id) {
                let callArgs = zip(args, argTypes).map { argument, type in
                    let literal = integerLiteralValues(argument.expr, ast: ctx.ast)
                    return CallArg(
                        label: argument.label, isSpread: argument.isSpread, type: type,
                        signedIntegerLiteral: literal.signed, unsignedIntegerLiteral: literal.unsigned,
                        isTrailingLambda: argument.isTrailingLambda
                    )
                }
                // Viability here means "some constructor accepts these
                // arguments" — the assignment-context expected type must not
                // participate, or calls like `LinkedHashMap()` inside a
                // generic bound would be rejected before the shortcut can
                // infer the type arguments itself.
                let probe = ctx.resolver.probeCall(
                    candidates: candidates,
                    call: CallExpr(
                        range: callRange, calleeName: calleeName, args: callArgs,
                        explicitTypeArgs: explicitTypeArgs
                    ),
                    expectedType: nil, ctx: sema
                )
                let argumentsFitConstructor = !probe.viableCandidates.isEmpty
                    || probe.failureDiagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" }
                guard argumentsFitConstructor else {
                    return nil
                }
            }
            let expectedCollectionArgs: [TypeID] = if let expectedType,
                                                       expectedType != sema.types.errorType,
                                                       case let .classType(expectedClassType) = sema.types.kind(of: expectedType)
            {
                expectedClassType.args.map { arg in
                    switch arg {
                    case let .invariant(type), let .in(type), let .out(type): type
                    case .star: sema.types.anyType
                    }
                }
            } else {
                []
            }
            let constructorElementType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                ?? expectedCollectionArgs.first
                ?? ([knownNames.hashSet, knownNames.linkedHashSet].contains(calleeName) ? argTypes.first.flatMap { argumentType in
                    guard case let .classType(argumentClassType) = sema.types.kind(
                        of: sema.types.makeNonNullable(argumentType)
                    ) else { return nil }
                    let elementArgument: TypeArg?
                    if calleeName == knownNames.linkedHashSet {
                        guard argTypes.count == 1,
                              let collection = sema.symbols.lookup(fqName: [
                                knownNames.kotlin, knownNames.collections, interner.intern("Collection")
                              ]) else { return nil }
                        elementArgument = sema.types.liftedNominalSupertypeArgs(
                            from: argumentClassType.classSymbol, childArgs: argumentClassType.args, to: collection
                        )?.first
                    } else {
                        elementArgument = argumentClassType.args.first
                    }
                    guard let firstArgument = elementArgument else { return nil }
                    return switch firstArgument {
                    case let .invariant(type), let .in(type), let .out(type): type
                    case .star: sema.types.anyType
                    }
                } : nil)
                ?? sema.types.anyType
            switch calleeName {
            case knownNames.arrayList:
                let arrayListElementType: TypeID = if let explicit = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs) {
                    explicit
                } else if let expected = expectedCollectionArgs.first {
                    expected
                } else if argTypes.count == 1,
                          let argumentType = argTypes.first,
                          case let .classType(argumentClassType) = sema.types.kind(of: argumentType),
                          let argumentElementType = argumentClassType.args.first
                {
                    switch argumentElementType {
                    case let .invariant(type), let .in(type), let .out(type): type
                    case .star: sema.types.anyType
                    }
                } else {
                    constructorElementType
                }
                let resultType = makeSyntheticListConstructorType(
                    name: resolvedName,
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: arrayListElementType
                )
                sema.bindings.markCollectionExpr(id)
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            case knownNames.hashSet:
                let resultType = makeSyntheticHashSetType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: constructorElementType
                )
                sema.bindings.markCollectionExpr(id)
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            case knownNames.linkedHashSet:
                let resultType = makeSyntheticLinkedHashSetType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: constructorElementType
                )
                sema.bindings.markCollectionExpr(id)
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            case knownNames.hashMap, knownNames.linkedHashMap:
                let inferredMapTypes = inferMapTypeArgumentsFromConstructorArgument(from: argTypes, ctx: ctx)
                let keyType = resolvedExplicitTypeArgument(at: 0, in: explicitTypeArgs)
                    ?? expectedCollectionArgs.first
                    ?? inferredMapTypes?.keyType
                    ?? sema.types.anyType
                let valueType = resolvedExplicitTypeArgument(at: 1, in: explicitTypeArgs)
                    ?? expectedCollectionArgs.dropFirst().first
                    ?? inferredMapTypes?.valueType
                    ?? sema.types.anyType
                let resultType = calleeName == knownNames.hashMap
                    ? makeSourceBackedHashMapType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        keyType: keyType,
                        valueType: valueType
                    )
                    : makeSourceBackedLinkedHashMapType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        keyType: keyType,
                        valueType: valueType
                    )
                sema.bindings.markCollectionExpr(id)
                sema.bindings.bindExprType(id, type: resultType)
                return resultType
            default:
                break
            }
        }
        return nil
    }
}
