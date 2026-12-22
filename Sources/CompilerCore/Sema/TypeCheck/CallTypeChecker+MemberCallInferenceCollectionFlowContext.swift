extension CallTypeChecker {
    final class MemberCallCollectionFlowContext {
        unowned let checker: CallTypeChecker
        let driver: TypeCheckDriver
        let id: ExprID
        let receiverID: ExprID
        let calleeName: InternedString
        let args: [CallArgument]
        let range: SourceRange
        let ctx: TypeInferenceContext
        let expectedType: TypeID?
        let explicitTypeArgs: [TypeID]
        let safeCall: Bool
        let ast: ASTModule
        let sema: SemaModule
        let interner: StringInterner
        let knownNames: KnownCompilerNames
        let receiverType: TypeID
        let receiverClassifier: ReceiverClassifier
        let receiverClassification: ReceiverClassification
        let isCollectionReceiver: Bool
        let isIterableReceiver: Bool
        let isArrayReceiver: Bool
        let isMapReceiver: Bool
        let isMutableListReceiver: Bool
        let isListReceiver: Bool
        let isListFactoryReceiver: Bool
        let isSyntheticSequenceReceiver: Bool
        let isSequenceReceiver: Bool
        let isSetReceiver: Bool
        let isEnumEntriesReceiver: Bool
        let isRangeReceiver: Bool
        let calleeStr: String
        let isIterableFilterFamilyHOF: Bool
        let isCollectionHOF: Bool
        let isSourceBackedGenericOnEach: Bool
        let isIterableDropFamily: Bool

        var collectionElementType: TypeID
        var collectionMapTypes: (key: TypeID, value: TypeID)
        var listResultType: TypeID
        var resultType: TypeID
        var sourceBackedSequenceAggregateTypeArguments: [TypeID]?
        var sourceBackedIterableAggregateTypeArguments: [TypeID]?
        var sourceBackedIterableAggregateMatchingParameterTypes: [TypeID]?
        var didReturnNil = false
        var foldAccumulatorType: TypeID?

        init(
            checker: CallTypeChecker,
            driver: TypeCheckDriver,
            request: MemberCallInferenceRequest,
            receiverType: TypeID,
            receiverClassifier: ReceiverClassifier,
            receiverClassification: ReceiverClassification,
            isCollectionReceiver: Bool,
            isIterableReceiver: Bool,
            isArrayReceiver: Bool,
            isMapReceiver: Bool,
            isMutableListReceiver: Bool,
            isListReceiver: Bool,
            isListFactoryReceiver: Bool,
            isSyntheticSequenceReceiver: Bool,
            isSequenceReceiver: Bool,
            isSetReceiver: Bool,
            isEnumEntriesReceiver: Bool,
            isRangeReceiver: Bool,
            calleeStr: String,
            isIterableFilterFamilyHOF: Bool,
            isCollectionHOF: Bool,
            isSourceBackedGenericOnEach: Bool,
            isIterableDropFamily: Bool
        ) {
            self.checker = checker
            self.driver = driver
            self.id = request.id
            self.receiverID = request.receiverID
            self.calleeName = request.calleeName
            self.args = request.args
            self.range = request.range
            self.ctx = request.ctx
            self.expectedType = request.expectedType
            self.explicitTypeArgs = request.explicitTypeArgs
            self.safeCall = request.safeCall
            self.ast = request.ast
            self.sema = request.sema
            self.interner = request.interner
            self.knownNames = request.knownNames
            self.receiverType = receiverType
            self.receiverClassifier = receiverClassifier
            self.receiverClassification = receiverClassification
            self.isCollectionReceiver = isCollectionReceiver
            self.isIterableReceiver = isIterableReceiver
            self.isArrayReceiver = isArrayReceiver
            self.isMapReceiver = isMapReceiver
            self.isMutableListReceiver = isMutableListReceiver
            self.isListReceiver = isListReceiver
            self.isListFactoryReceiver = isListFactoryReceiver
            self.isSyntheticSequenceReceiver = isSyntheticSequenceReceiver
            self.isSequenceReceiver = isSequenceReceiver
            self.isSetReceiver = isSetReceiver
            self.isEnumEntriesReceiver = isEnumEntriesReceiver
            self.isRangeReceiver = isRangeReceiver
            self.calleeStr = calleeStr
            self.isIterableFilterFamilyHOF = isIterableFilterFamilyHOF
            self.isCollectionHOF = isCollectionHOF
            self.isSourceBackedGenericOnEach = isSourceBackedGenericOnEach
            self.isIterableDropFamily = isIterableDropFamily
            collectionElementType = sema.types.errorType
            collectionMapTypes = (key: sema.types.errorType, value: sema.types.errorType)
            listResultType = sema.types.errorType
            resultType = sema.types.errorType
        }
    }
}

extension CallTypeChecker.MemberCallCollectionFlowContext {
    func lookupStdlibSymbol(_ name: String, symbols: SymbolTable, interner: StringInterner) -> SymbolID? {
        checker.lookupStdlibSymbol(name, symbols: symbols, interner: interner)
    }

    func makeSyntheticSequenceType(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        elementType: TypeID
    ) -> TypeID {
        checker.makeSyntheticSequenceType(
            symbols: symbols,
            types: types,
            interner: interner,
            elementType: elementType
        )
    }

    func getCollectionElementType(_ type: TypeID, sema: SemaModule, interner: StringInterner) -> TypeID {
        checker.getCollectionElementType(type, sema: sema, interner: interner)
    }

    func inferredLambdaReturnType(
        argExpr: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> TypeID {
        checker.inferredLambdaReturnType(argExpr: argExpr, ast: ast, sema: sema)
    }

    func extractListElementType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        checker.extractListElementType(type, sema: sema, interner: interner)
    }

    func extractIterableOrSequenceElementType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID {
        checker.extractIterableOrSequenceElementType(type, sema: sema, interner: interner)
    }

    func resolvedCollectionElementType(
        receiverID: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner,
        ctx: TypeInferenceContext
    ) -> TypeID {
        checker.resolvedCollectionElementType(
            receiverID: receiverID,
            receiverType: receiverType,
            sema: sema,
            interner: interner,
            ctx: ctx)
    }

    func mutableCollectionDestinationExpectedType(
        argumentExpr: ExprID,
        elementType: TypeID,
        expectedType: TypeID?,
        sema: SemaModule,
        interner: StringInterner,
        ast: ASTModule
    ) -> TypeID? {
        checker.mutableCollectionDestinationExpectedType(
            argumentExpr: argumentExpr,
            elementType: elementType,
            expectedType: expectedType,
            sema: sema,
            interner: interner,
            ast: ast
        )
    }

    func typeContainsNothingType(_ type: TypeID, sema: SemaModule, depth: Int = 0) -> Bool {
        checker.typeContainsNothingType(type, sema: sema, depth: depth)
    }

    func isInferableNestedCallExpr(_ expr: ExprID, ast: ASTModule) -> Bool {
        checker.isInferableNestedCallExpr(expr, ast: ast)
    }

    func concreteNestedCallExpectedType(
        originalArgumentType: TypeID,
        boundType: TypeID,
        sema: SemaModule
    ) -> TypeID? {
        checker.concreteNestedCallExpectedType(
            originalArgumentType: originalArgumentType,
            boundType: boundType,
            sema: sema
        )
    }

    func bindCallAndResolveReturnType(
        _ id: ExprID,
        chosen: SymbolID,
        resolved: ResolvedCall,
        sema: SemaModule
    ) -> TypeID {
        checker.bindCallAndResolveReturnType(id, chosen: chosen, resolved: resolved, sema: sema)
    }

    func isCollectionLikeType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        checker.isCollectionLikeType(receiverType, sema: sema, interner: interner)
    }

    func extensionSyntheticFallbackReceiverMatches(
        callSiteReceiver: TypeID,
        declaredReceiver: TypeID,
        sema: SemaModule
    ) -> Bool {
        checker.extensionSyntheticFallbackReceiverMatches(
            callSiteReceiver: callSiteReceiver,
            declaredReceiver: declaredReceiver,
            sema: sema
        )
    }
}


extension CallTypeChecker {
    /// A referenced destination already has a declared or inferred type.
    /// Leave nested factory/lambda contextual inference to the existing path
    /// until candidate-specific destination inference is shared.
    func canResolveNamedSequenceDestinationNormally(
        _ arguments: [CallArgument],
        ctx: TypeInferenceContext
    ) -> Bool {
        guard arguments.count == 1, case .nameRef? = ctx.ast.arena.expr(arguments[0].expr) else { return false }
        let sema = ctx.sema
        let names = KnownCompilerNames(interner: ctx.interner)
        let sequenceFQName = names.kotlinSequencesPackage + [ctx.interner.intern("Sequence")]
        return sema.symbols.lookupAll(fqName: names.kotlinSequencesPackage + [names.toCollection]).contains { symbol in
            guard sema.symbols.isSourceBackedSymbol(symbol),
                  let signature = sema.symbols.functionSignature(for: symbol),
                  signature.parameterTypes.count == 1,
                  let recv = signature.receiverType,
                  let owner = driver.helpers.nominalSymbol(of: recv, types: sema.types)
            else { return false }
            return sema.symbols.symbol(owner)?.fqName == sequenceFQName
        }
    }
}
