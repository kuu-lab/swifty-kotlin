// swiftlint:disable file_length

extension CallLowerer {
    func usesKotlinZipPairOverload(_ chosenCallee: SymbolID?, sema: SemaModule) -> Bool {
        guard let chosenCallee else { return false }
        return sema.symbols.isSourceBackedSymbol(chosenCallee) && !sema.symbols.isSyntheticStubSymbol(chosenCallee)
    }

    func isCollectionHOFCallee(
        _ calleeName: InternedString,
        interner: StringInterner
    ) -> Bool {
        [
            "map", "filter", "mapNotNull", "firstNotNullOf", "firstNotNullOfOrNull", "forEach", "flatMap", "flatMapIndexed",
            "any", "none", "all", "fold", "foldRight", "reduce", "reduceRight", "scan", "scanIndexed",
            "runningFold", "runningFoldIndexed", "runningReduce", "runningReduceIndexed", "groupBy", "groupingBy",
            "aggregate", "aggregateTo",
            "sortedBy", "count", "first", "last", "find", "firstOrNull", "lastOrNull", "distinctBy",
            "associateBy", "associateWith", "associate",
            "forEachIndexed", "mapIndexed", "mapIndexedNotNull", "filterIndexed", "sumOf", "sumBy", "sumByDouble", "mapValues", "mapValuesTo", "mapKeys", "mapKeysTo", "filterKeys", "filterValues",
            "getOrElse", "elementAtOrElse", "getOrPut",
            "maxBy", "minBy", "min", "maxByOrNull", "minByOrNull", "maxOfOrNull", "minOfOrNull",
            "maxOf", "minOf",
            "maxWith", "maxWithOrNull", "minWith", "minWithOrNull",
            "maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull",
            "indexOfFirst", "indexOfLast", "binarySearch", "binarySearchBy", "reduceIndexed", "reduceIndexedOrNull", "reduceRightOrNull", "reduceRightIndexed", "reduceRightIndexedOrNull", "foldIndexed", "foldRightIndexed",
            "sortedByDescending", "sortedWith", "partition", "zip", "zipWithNext",
            "takeWhile", "takeLastWhile", "dropWhile", "dropLastWhile", "filterNot", "findLast",
            "trim", "trimStart", "trimEnd",
            "sortWith", "sortBy", "sortByDescending",
            "onEach", "onEachIndexed",
            "ifEmpty",
            "ifBlank",
            "chunked", "chunkedSequence", "windowed", "copyOf",
            "toComponents",
            "onSuccess", "onFailure", "recover", "recoverCatching",
            "collect", "collectLatest",
        ].contains(interner.resolve(calleeName))
    }

    private func collectionHOFCallableInfo(
        loweredArgID: KIRExprID,
        argExprID: ExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> KIRCallableValueInfo? {
        let isMarked = sema.bindings.isCollectionHOFLambdaExpr(argExprID)
        let info = driver.ctx.callableValueInfo(for: loweredArgID)
        guard let info else {
            guard isMarked, case let .symbolRef(symbol)? = arena.expr(loweredArgID) else {
                return nil
            }
            return KIRCallableValueInfo(
                symbol: symbol,
                callee: interner.intern(""),
                captureArguments: arena.lambdaCaptureArgsBySymbol[symbol] ?? [],
                hasClosureParam: true
            )
        }
        if isMarked, info.hasClosureParam { return info }
        guard !info.hasClosureParam else { return nil }
        return makeCollectionHOFCallableAdapter(
            callableInfo: info,
            loweredArgID: loweredArgID,
            argExprID: argExprID,
            sema: sema,
            arena: arena,
            interner: interner,
            namePrefix: "kk_hof_adapter",
            symbolIDOffsetBase: -700_000
        )
    }

    func addCollectionHOFClosureArguments(
        loweredArgIDs: [KIRExprID],
        argExprIDs: [ExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> [KIRExprID] {
        guard loweredArgIDs.count == argExprIDs.count else {
            return loweredArgIDs
        }
        var finalArgs: [KIRExprID] = []
        finalArgs.reserveCapacity(loweredArgIDs.count + 1)

        for (loweredArgID, argExprID) in zip(loweredArgIDs, argExprIDs) {
            let callableInfo = collectionHOFCallableInfo(
                loweredArgID: loweredArgID, argExprID: argExprID,
                sema: sema, arena: arena, interner: interner
            )
            guard let callableInfo else {
                finalArgs.append(loweredArgID)
                continue
            }

            let fnPtrExpr = emitRegisteredCallableRef(
                callableInfo, type: arena.exprType(loweredArgID) ?? sema.types.anyType,
                arena: arena, instructions: &instructions
            )
            finalArgs.append(fnPtrExpr)
            let closureRaw = makeClosureRawOrBoxedArgument(
                callableInfo: callableInfo,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            )
            finalArgs.append(closureRaw)
        }

        return finalArgs
    }

    func makeComparatorObjectArgumentPair(
        loweredComparatorID: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        instructions: inout [KIRInstruction]
    ) -> [KIRExprID] {
        let zeroExpr = arena.appendExpr(.intLiteral(0), type: sema.types.intType)
        instructions.append(.constValue(result: zeroExpr, value: .intLiteral(0)))
        return [loweredComparatorID, zeroExpr]
    }

    func adaptComparatorFactoryArgumentsForCollectionHOF(
        calleeName: InternedString,
        loweredArgIDs: [KIRExprID],
        argExprIDs: [ExprID],
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> [KIRExprID] {
        let comparatorOnlyHOFNames: Set<String> = [
            "sortWith", "maxWith", "maxWithOrNull", "minWith", "minWithOrNull",
        ]
        _ = argExprIDs
        guard comparatorOnlyHOFNames.contains(interner.resolve(calleeName)),
              loweredArgIDs.count == 1,
              let comparatorArgID = loweredArgIDs.first
        else {
            return loweredArgIDs
        }
        return makeComparatorObjectArgumentPair(
            loweredComparatorID: comparatorArgID,
            sema: sema,
            arena: arena,
            instructions: &instructions
        )
    }
}
