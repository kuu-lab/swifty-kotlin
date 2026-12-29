// swiftlint:disable file_length
import RuntimeABI

extension CallTypeChecker {
    private func collectionFallbackProjectedType(_ argument: TypeArg, sema: SemaModule) -> TypeID {
        switch argument {
        case let .invariant(type), let .out(type), let .in(type): type
        case .star: sema.types.anyType
        }
    }

    func collectionSumResultType(elementType: TypeID, sema: SemaModule) -> TypeID? {
        switch sema.types.kind(of: elementType) {
        case .primitive(.byte, .nonNull), .primitive(.short, .nonNull), .primitive(.int, .nonNull):
            return sema.types.intType
        case .primitive(.long, .nonNull):
            return sema.types.longType
        case .primitive(.float, .nonNull):
            return sema.types.floatType
        case .primitive(.double, .nonNull):
            return sema.types.doubleType
        case .primitive(.ubyte, .nonNull), .primitive(.ushort, .nonNull), .primitive(.uint, .nonNull):
            return sema.types.uintType
        case .primitive(.ulong, .nonNull):
            return sema.types.ulongType
        default:
            return nil
        }
    }

    private func stdlibSurfaceResultType(
        for spec: StdlibSurfaceSpec,
        memberName: InternedString,
        receiverElementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        let knownNames = KnownCompilerNames(interner: interner)
        switch spec.returnStrategy {
        case .any, .nullableAny, .receiver,
             .destinationArgument, .double, .list, .set, .map:
            return nil
        case .receiverElement:
            return receiverElementType
        case .nullableReceiverElement:
            return sema.types.makeNullable(receiverElementType)
        case .unit:
            return sema.types.unitType
        case .boolean:
            return sema.types.booleanType
        case .int:
            return sema.types.intType
        case .sequence:
            let elementType = memberName == knownNames.filterNotNull
                ? sema.types.makeNonNullable(receiverElementType)
                : receiverElementType
            return makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: elementType
            )
        }
    }

    func collectionFallbackResultType(
        memberName: InternedString,
        receiverElementType: TypeID,
        isMapReceiver: Bool,
        isListReceiver: Bool,
        isSetReceiver: Bool,
        isSequenceReceiver: Bool = false,
        isMutableReceiver: Bool = false,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        sema: SemaModule,
        expectedType: TypeID? = nil,
        interner: StringInterner
    ) -> TypeID {
        let knownNames = KnownCompilerNames(interner: interner)
        let surfaceOwnerKinds = stdlibSurfaceOwnerKindsForCollectionFallback(
            isIterableReceiver: true,
            isListReceiver: isListReceiver,
            isSequenceReceiver: isSequenceReceiver,
            isMapReceiver: isMapReceiver,
            isSetReceiver: isSetReceiver
        )
        if memberName == knownNames.chunked, args.count == 1 {
            let chunkType = makeSyntheticListType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: receiverElementType
            )
            if isSequenceReceiver {
                return makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: chunkType
                )
            }
            if let listSymbol = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsListFQName) {
                return sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.out(chunkType)],
                    nullability: .nonNull
                )))
            }
        }
        // This receiver-only fallback must narrow the element before generic
        // catalog result inference, which otherwise retains the nullable argument.
        if memberName == knownNames.requireNoNulls, args.isEmpty {
            let elementType = sema.types.makeNonNullable(receiverElementType)
            if isSequenceReceiver {
                return makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: elementType
                )
            }
            let owner = isListReceiver
                ? knownNames.kotlinCollectionsListFQName
                : knownNames.kotlinCollectionsIterableFQName
            if let ownerSymbol = sema.symbols.lookupNominal(fqName: owner) {
                return sema.types.make(.classType(ClassType(
                    classSymbol: ownerSymbol,
                    args: [isListReceiver ? .invariant(elementType) : .out(elementType)],
                    nullability: .nonNull
                )))
            }
        }

        if let surfaceSpec = stdlibSurfaceSpecForCollectionFallback(
            memberName: memberName,
            argCount: args.count,
            ownerKinds: surfaceOwnerKinds,
            interner: interner
        ),
           let resultType = stdlibSurfaceResultType(
            for: surfaceSpec,
            memberName: memberName,
            receiverElementType: receiverElementType,
            sema: sema,
            interner: interner
           ) {
            return resultType
        }
        let intReturningMembers = knownNames.intReturningMembers
        if intReturningMembers.contains(memberName) {
            return sema.types.make(.primitive(.int, .nonNull))
        }

        let transformExpr: ExprID? = if memberName == knownNames.chunked, args.count == 2 {
            args[1].expr
        } else if memberName == knownNames.windowed, (2...4).contains(args.count),
                  let lastExpr = args.last?.expr,
                  let lastExprNode = ctx.ast.arena.expr(lastExpr),
                  lastExprNode.isLambdaOrCallableRef
        {
            lastExpr
        } else {
            nil
        }
        if let transformExpr {
            let lambdaReturnType = collectionFallbackTransformResultType(
                transformExpr: transformExpr,
                ctx: ctx,
                sema: sema
            )

            if isSequenceReceiver {
                return makeSyntheticSequenceType(
                    symbols: sema.symbols,
                    types: sema.types,
                    interner: interner,
                    elementType: lambdaReturnType
                )
            }

            if let listSymbol = sema.symbols.lookupByShortName(knownNames.list).first {
                return sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.out(lambdaReturnType)],
                    nullability: .nonNull
                )))
            }
            return sema.types.anyType
        }

        if memberName == knownNames.windowed {
            let lastArgIsFunctionLike: Bool = if let lastExpr = args.last?.expr,
                                                 let lastExprNode = ctx.ast.arena.expr(lastExpr) {
                lastExprNode.isLambdaOrCallableRef
            } else {
                false
            }
            if !lastArgIsFunctionLike,
               let listSymbol = sema.symbols.lookupByShortName(knownNames.list).first
            {
                let windowType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(receiverElementType)],
                    nullability: .nonNull
                )))
                if isSequenceReceiver {
                    return makeSyntheticSequenceType(
                        symbols: sema.symbols,
                        types: sema.types,
                        interner: interner,
                        elementType: windowType
                    )
                }
                return sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.out(windowType)],
                    nullability: .nonNull
                )))
            }
        }

        let boolReturningMembers = knownNames.boolReturningMembers
        if boolReturningMembers.contains(memberName) {
            return sema.types.make(.primitive(.boolean, .nonNull))
        }

        if memberName == knownNames.sortBy ||
            memberName == knownNames.sortByDescending ||
            memberName == knownNames.clear
        {
            return sema.types.unitType
        }

        if memberName == knownNames.joinToString {
            return sema.types.stringType
        }

        if memberName == knownNames.toCollection,
           let firstArg = args.first
        {
            return sema.bindings.exprTypes[firstArg.expr] ?? sema.types.anyType
        }

        if isSequenceReceiver && (memberName == knownNames.firstOrNull || memberName == knownNames.lastOrNull) {
            return sema.types.makeNullable(receiverElementType)
        }

        if memberName == knownNames.elementAtOrElse {
            return receiverElementType
        }

        if memberName == knownNames.plus || memberName == knownNames.minus {
            if case let .classType(entryType) = sema.types.kind(of: receiverElementType),
               entryType.args.count >= 2
            {
                let keyArg = entryType.args[0]
                let valueArg = entryType.args[1]
                if let mapSymbol = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsMapFQName) {
                    // Map.Entry<out K, out V> declares K covariantly, but the enclosing
                    // Map<K, V> declares K invariant. Reusing keyArg's `.out` projection
                    // as-is here would make this reconstructed type a strict supertype of
                    // Map<K, V>, which callers expecting the exact type (e.g. a data class
                    // copy() parameter) would then reject. Project K back to `.invariant`.
                    let keyType: TypeID = collectionFallbackProjectedType(keyArg, sema: sema)
                    return sema.types.make(.classType(ClassType(
                        classSymbol: mapSymbol,
                        args: [.invariant(keyType), valueArg],
                        nullability: .nonNull
                    )))
                }
            }
            return sema.types.anyType
        }

        if memberName == knownNames.min {
            return receiverElementType
        }

        if memberName == knownNames.maxOrNull
            || memberName == knownNames.minOrNull
        {
            return sema.types.makeNullable(receiverElementType)
        }

        if memberName == knownNames.toList,
           let listSymbol = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsListFQName)
        {
            return sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.invariant(receiverElementType)],
                nullability: .nonNull
            )))
        }

        if memberName == knownNames.toMutableList,
           let mutableListSymbol = sema.symbols.lookupByShortName(knownNames.mutableList).first
        {
            return sema.types.make(.classType(ClassType(
                classSymbol: mutableListSymbol,
                args: [.invariant(receiverElementType)],
                nullability: .nonNull
            )))
        }

        if memberName == knownNames.reduceOrNull
            || memberName == knownNames.reduceIndexedOrNull
        {
            return sema.types.makeNullable(receiverElementType)
        }

        let listPreservingMembers = knownNames.listPreservingMembers
        if memberName == knownNames.shuffled, isSequenceReceiver {
            return makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: receiverElementType
            )
        }
        if memberName == knownNames.sorted || memberName == knownNames.sortedDescending,
           isSequenceReceiver
        {
            return makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: receiverElementType
            )
        }
        if listPreservingMembers.contains(memberName),
           let listSymbol = sema.symbols.lookupByShortName(knownNames.list).first
        {
            return sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.invariant(receiverElementType)],
                nullability: .nonNull
            )))
        }

        if memberName == knownNames.unzip,
           let listSymbol = sema.symbols.lookupByShortName(knownNames.list).first,
           let pairSymbol = sema.symbols.lookupByShortName(knownNames.pair).first
        {
            let aType: TypeID
            let bType: TypeID
            if case let .classType(pairClassType) = sema.types.kind(of: receiverElementType),
               pairClassType.args.count >= 2
            {
                aType = collectionFallbackProjectedType(pairClassType.args[0], sema: sema)
                bType = collectionFallbackProjectedType(pairClassType.args[1], sema: sema)
            } else {
                aType = sema.types.anyType
                bType = sema.types.anyType
            }
            let listAType = sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.invariant(aType)],
                nullability: .nonNull
            )))
            let listBType = sema.types.make(.classType(ClassType(
                classSymbol: listSymbol,
                args: [.invariant(bType)],
                nullability: .nonNull
            )))
            return sema.types.make(.classType(ClassType(
                classSymbol: pairSymbol,
                args: [.out(listAType), .out(listBType)],
                nullability: .nonNull
            )))
        }

        if memberName == knownNames.iterator {
            if isMutableReceiver,
               let mutableIteratorSymbol = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsMutableIteratorFQName)
            {
                return sema.types.make(.classType(ClassType(
                    classSymbol: mutableIteratorSymbol,
                    args: [.out(receiverElementType)],
                    nullability: .nonNull
                )))
            }
            if let iteratorSymbol = sema.symbols.lookup(fqName: knownNames.kotlinCollectionsIteratorFQName) {
                return sema.types.make(.classType(ClassType(
                    classSymbol: iteratorSymbol,
                    args: [.out(receiverElementType)],
                    nullability: .nonNull
                )))
            }
        }

        if isSequenceReceiver,
           memberName == knownNames.windowed,
           args.count == 4
        {
            let transformExpr = args[3].expr
            let transformType = sema.bindings.exprTypes[transformExpr] ?? sema.types.anyType
            let transformedElementType: TypeID
            if case let .functionType(fnType) = sema.types.kind(of: sema.types.makeNonNullable(transformType)) {
                transformedElementType = fnType.returnType
            } else {
                transformedElementType = sema.types.anyType
            }
            return makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: transformedElementType
            )
        }

        if memberName == knownNames.asSequence {
            return makeSyntheticSequenceType(
                symbols: sema.symbols,
                types: sema.types,
                interner: interner,
                elementType: receiverElementType
            )
        }

        return sema.types.anyType
    }

    private func collectionFallbackTransformResultType(
        transformExpr: ExprID,
        ctx: TypeInferenceContext,
        sema: SemaModule
    ) -> TypeID {
        if let lambdaNode = ctx.ast.arena.expr(transformExpr),
           case let .lambdaLiteral(_, body: bodyExprID, _, _) = lambdaNode,
           let bodyType = sema.bindings.exprTypes[bodyExprID]
        {
            if bodyType != sema.types.nothingType {
                return bodyType
            }
            if !sema.bindings.lambdaReturnTargets.values.contains(transformExpr) {
                return sema.types.nothingType
            }
        }
        if let transformType = sema.bindings.exprTypes[transformExpr],
           case let .functionType(fnType) = sema.types.kind(of: transformType),
           fnType.returnType != sema.types.anyType
        {
            return fnType.returnType
        }
        return sema.types.anyType
    }

    private func stdlibSurfaceLambdaExpectation(
        for spec: StdlibSurfaceSpec,
        receiverElementType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> (argumentIndex: Int, expectedType: TypeID)? {
        guard case let .receiverElement(argumentIndex, returnStrategy) = spec.lambdaExpectation else {
            return nil
        }
        let parameterTypes = [receiverElementType]
        _ = KnownCompilerNames(interner: interner)
        let returnType: TypeID
        switch returnStrategy {
        case .boolean:
            returnType = sema.types.booleanType
        case .unit:
            returnType = sema.types.unitType
        case .any, .nullableAny, .int, .double, .destinationElement, .destinationMapKey,
             .destinationMapValue, .collectionOfDestinationElement, .pairOfDestinationKeyValue:
            return nil
        }
        let expectedType = sema.types.make(.functionType(FunctionType(
            params: parameterTypes,
            returnType: returnType,
            isSuspend: false,
            nullability: .nonNull
        )))
        return (argumentIndex: argumentIndex, expectedType: expectedType)
    }

    func collectionFallbackLambdaExpectation(
        memberName: InternedString,
        argCount: Int,
        receiverElementType: TypeID,
        isMapReceiver: Bool,
        isSetReceiver: Bool,
        isMutableMapReceiver: Bool,
        args: [CallArgument],
        ctx: TypeInferenceContext,
        interner: StringInterner,
        sema: SemaModule
    ) -> (argumentIndex: Int, expectedType: TypeID)? {
        let knownNames = KnownCompilerNames(interner: interner)
        let surfaceOwnerKinds: [StdlibSurfaceOwnerKind] = if isMapReceiver {
            [.map]
        } else if isSetReceiver {
            [.set]
        } else {
            [.list, .sequence]
        }
        if let surfaceSpec = stdlibSurfaceSpecForCollectionFallback(
            memberName: memberName,
            argCount: argCount,
            ownerKinds: surfaceOwnerKinds,
            interner: interner
        ),
           let surfaceExpectation = stdlibSurfaceLambdaExpectation(
            for: surfaceSpec,
            receiverElementType: receiverElementType,
            sema: sema,
            interner: interner
           ) {
            return surfaceExpectation
        }

        func lambdaExpectation(
            at index: @autoclosure () -> Int,
            params: @autoclosure () -> [TypeID],
            returns result: @autoclosure () -> TypeID
        ) -> (argumentIndex: Int, expectedType: TypeID) {
            let expectedType = sema.types.make(.functionType(FunctionType(
                params: params(),
                returnType: result(),
                isSuspend: false,
                nullability: .nonNull
            )))
            return (argumentIndex: index(), expectedType: expectedType)
        }

        if knownNames.oneParamMembers.contains(memberName), argCount == 1 {
            let lambdaReturnType = memberName == knownNames.count
                ? sema.types.booleanType
                : sema.types.nullableAnyType
            return lambdaExpectation(at: 0, params: [receiverElementType], returns: lambdaReturnType)
        }

        if memberName == knownNames.chunked, argCount == 2 {
            let listType: TypeID
            if let listSymbol = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsListFQName) {
                listType = sema.types.make(.classType(ClassType(
                    classSymbol: listSymbol,
                    args: [.invariant(receiverElementType)],
                    nullability: .nonNull
                )))
            } else {
                listType = sema.types.anyType
            }
            return lambdaExpectation(at: 1, params: [listType], returns: sema.types.nullableAnyType)
        }

        if memberName == knownNames.windowed, (2...4).contains(argCount) {
            let lastArgIsFunctionLike: Bool = if let lastExpr = args.last?.expr,
                                                 let lastExprNode = ctx.ast.arena.expr(lastExpr) {
                lastExprNode.isLambdaOrCallableRef
            } else {
                false
            }
            if lastArgIsFunctionLike {
                let listType: TypeID
                if let listSymbol = sema.symbols.lookupNominal(fqName: knownNames.kotlinCollectionsListFQName) {
                    listType = sema.types.make(.classType(ClassType(
                        classSymbol: listSymbol,
                        args: [.invariant(receiverElementType)],
                        nullability: .nonNull
                    )))
                } else {
                    listType = sema.types.anyType
                }
                return lambdaExpectation(at: argCount - 1, params: [listType], returns: sema.types.nullableAnyType)
            }
        }

        if memberName == knownNames.joinToString, (1...4).contains(argCount) {
            let lastArgIsFunctionLike: Bool = if let lastExpr = args.last?.expr,
                                                 let lastExprNode = ctx.ast.arena.expr(lastExpr) {
                lastExprNode.isLambdaOrCallableRef
            } else {
                false
            }
            if lastArgIsFunctionLike {
                return lambdaExpectation(at: argCount - 1, params: [receiverElementType], returns: sema.types.anyType)
            }
        }

        if memberName == knownNames.reduce || memberName == knownNames.reduceOrNull, argCount == 1 {
            return lambdaExpectation(at: 0, params: [sema.types.anyType, sema.types.anyType], returns: sema.types.anyType)
        }

        if memberName == knownNames.reduceIndexed, argCount == 1 {
            return lambdaExpectation(at: 0, params: [sema.types.intType, sema.types.anyType, sema.types.anyType], returns: sema.types.anyType)
        }

        if memberName == knownNames.reduceIndexedOrNull, argCount == 1 {
            let params: [TypeID] = [sema.types.intType, receiverElementType, receiverElementType]
            return lambdaExpectation(at: 0, params: params, returns: receiverElementType)
        }

        if memberName == knownNames.sortedWith, argCount == 1 {
            let comparatorFQName: [InternedString] = knownNames.kotlinComparatorFQName
            let expectedType: TypeID = if let comparatorSymbol = sema.symbols.lookup(fqName: comparatorFQName) {
                sema.types.make(.classType(ClassType(
                    classSymbol: comparatorSymbol,
                    args: [.in(receiverElementType)],
                    nullability: .nonNull
                )))
            } else {
                sema.types.anyType
            }
            return (argumentIndex: 0, expectedType: expectedType)
        }

        if memberName == knownNames.elementAtOrElse, argCount == 2 {
            return lambdaExpectation(at: 1, params: [sema.types.intType], returns: receiverElementType)
        }

        return nil
    }
}

/// Argument shape of the supported declarationless List window/chunk bridges.
/// Mapping uses the same Lean scan as a real declaration; this is not a
/// synthetic symbol or overload candidate. Both phases consume this shape.
struct BootstrapListWindowChunkArguments {
    enum Shape: String {
        case windowed, chunked

        init?(name: InternedString, knownNames: KnownCompilerNames) {
            if name == knownNames.windowed { self = .windowed }
            else if name == knownNames.chunked { self = .chunked }
            else { return nil }
        }

        var transformParameter: Int { self == .windowed ? 3 : 1 }
        var booleanParameter: Int? { self == .windowed ? 2 : nil }
    }
    let shape: Shape
    let argumentByParameter: [Int: Int]
    var transformArgument: Int? { argumentByParameter[shape.transformParameter] }

    static func isDeclarationless(sema: SemaModule, interner: StringInterner) -> Bool {
        let names = KnownCompilerNames(interner: interner)
        guard let list = sema.symbols.lookupNominal(fqName: names.kotlinCollectionsListFQName)
        else { return false }
        return sema.symbols.isSyntheticStubSymbol(list) && !sema.symbols.isSourceBackedSymbol(list)
    }

    static func resolve(
        shape: Shape, args: [CallArgument], callRange: SourceRange, ast: ASTModule,
        sema: SemaModule, interner: StringInterner
    ) -> Self? {
        guard isDeclarationless(sema: sema, interner: interner),
              !args.contains(where: \.isSpread)
        else { return nil }
        let labels = shape == .windowed ? ["size", "step", "partialWindows", "transform"] : ["size", "transform"]
        let names: [InternedString?] = labels.map(interner.intern)
        let callArgs = args.map {
            CallArg.source($0, type: sema.bindings.exprType(for: $0.expr) ?? sema.types.anyType,
                           callRange: callRange, ast: ast)
        }
        func mapping(transform: Bool) -> Self? {
            let count = shape.transformParameter + (transform ? 1 : 0)
            let defaults = (0..<count).map { $0 > 0 && $0 < shape.transformParameter }
            guard case let .success(mappings) = OverloadResolver.mapArgumentShape(
                names: Array(names.prefix(count)),
                hasDefaults: defaults, isVararg: Array(repeating: false, count: count),
                isCallableParameter: { transform && $0 == shape.transformParameter }, callArgs: callArgs,
                isCallableArgument: { index in
                    let argument = callArgs[index]
                    return argument.isLambdaLiteral || argument.isCallableReference
                        || sema.types.uniqueStructuralFunctionType(for: argument.type) != nil
                        || sema.types.nominalFunctionType(for: argument.type) != nil
                }
            ) else { return nil }
            return Self(shape: shape, argumentByParameter: Dictionary(uniqueKeysWithValues:
                mappings.parameterMapping.map { ($0.value, $0.key) }))
        }
        return mapping(transform: true) ?? mapping(transform: false)
    }
}
