extension KIRLoweringDriver {
    func emitAnnotationFactories(shared: KIRLoweringSharedContext, compilationCtx: CompilationContext) {
        for (symbol, expression) in shared.sema.bindings.annotationFactoryExpressions.sorted(by: {
            $0.key.rawValue < $1.key.rawValue
        }) {
            if let range = shared.ast.arena.exprRange(expression),
               let file = shared.ast.file(for: range.start.file),
               shouldSkipAnnotationFactoryFile(file, compilationCtx: compilationCtx) { continue }
            ctx.resetScopeForFunction()
            ctx.beginCallableLoweringScope()
            ctx.setCurrentFunctionSymbol(symbol)
            var body: KIRLoweringEmitContext = [.beginBlock]
            let value = lowerExpr(expression, shared: shared, emit: &body)
            let markResult = shared.arena.appendTemporary(type: shared.sema.types.intType)
            body.append(.call(
                callee: shared.interner.intern("__kk_annotation_mark_reflection_materialized"),
                arguments: [value],
                result: markResult,
                canThrow: false
            ))
            body.append(.returnValue(value))
            body.append(.endBlock)
            guard let name = shared.sema.symbols.symbol(symbol)?.name else { continue }
            _ = shared.arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: name, params: [], returnType: shared.sema.types.anyType,
                body: body.instructions, isSuspend: false, isInline: false,
                instructionLocations: body.instructionLocations
            )))
            _ = ctx.drainGeneratedCallableDecls()
            ctx.clearImplicitReceiver()
            ctx.setCurrentFunctionSymbol(nil)
        }
    }

    private func shouldSkipAnnotationFactoryFile(_ file: ASTFile, compilationCtx: CompilationContext) -> Bool {
        shouldSkipBundledFileForOutput(file, compilationCtx: compilationCtx)
    }
}

extension KIRLoweringDriver {
    func appendKClassObjectRegistration(
        objectSymbol: SymbolID,
        objectType: TypeID,
        ensureInitSymbol: SymbolID,
        shared: KIRLoweringSharedContext,
        instructions: inout [KIRInstruction]
    ) {
        let arena = shared.arena
        let sema = shared.sema
        let interner = shared.interner
        let token = RuntimeTypeCheckToken.encode(type: objectType, sema: sema, interner: interner)
        let tokenExpr = arena.appendExpr(.intLiteral(token), type: sema.types.intType)
        let objectExpr = arena.appendTemporary(type: objectType)
        let initializerExpr = arena.appendExpr(.symbolRef(ensureInitSymbol), type: sema.types.intType)
        instructions.append(.constValue(result: tokenExpr, value: .intLiteral(token)))
        // Erased bound literals recover only the singleton's runtime type ID.
        // Register its names eagerly, before any direct class literal is evaluated.
        callLowerer.emitClassLiteralMetadataRegistration(
            classRefTargetType: objectType, typeTokenExpr: tokenExpr,
            sema: sema, arena: arena, interner: interner, instructions: &instructions
        )
        instructions.append(contentsOf: [
            .loadGlobal(result: objectExpr, symbol: objectSymbol),
            .constValue(result: initializerExpr, value: .symbolRef(ensureInitSymbol)),
            .call(callee: interner.intern("__kk_kclass_register_object"),
                  arguments: [tokenExpr, objectExpr, initializerExpr],
                  result: arena.appendTemporary(type: sema.types.intType), canThrow: false),
        ])
    }
}

/// `lateinit` storage must hold `runtimeNullSentinelInt` until it is first
/// assigned: `kk_lateinit_get_or_throw` / `kk_lateinit_is_initialized`
/// compare against that sentinel, while a freshly allocated object (or a
/// zero-initialized module global backing a singleton) holds `0`, which the
/// read path would treat as a live value.
///
/// kotlinc emits no store for a `lateinit` without an initializer — the JVM
/// default `null` is already the sentinel. Here the seed must therefore run
/// *before* the superclass constructor, so a virtual call made from a
/// superclass `init` block that assigns the property is not wiped by a store
/// at the property's position in `classBodyInitOrder`.
extension KIRLoweringDriver {
    func lateinitSentinelPropertySymbols(
        _ memberProperties: [DeclID],
        shared: KIRLoweringSharedContext
    ) -> [SymbolID] {
        memberProperties.compactMap { propDeclID in
            guard let decl = shared.ast.arena.decl(propDeclID),
                  case let .propertyDecl(prop) = decl,
                  prop.modifiers.contains(.lateinit),
                  prop.initializer == nil,
                  prop.delegateExpression == nil,
                  prop.explicitBackingField == nil
            else {
                return nil
            }
            return shared.sema.bindings.declSymbols[propDeclID]
        }
    }

    func nullInitializerPropertySymbols(
        _ memberProperties: [DeclID],
        shared: KIRLoweringSharedContext
    ) -> [SymbolID] {
        memberProperties.compactMap { propDeclID in
            guard let decl = shared.ast.arena.decl(propDeclID),
                  case let .propertyDecl(prop) = decl,
                  let initializer = prop.initializer,
                  case .nullLiteral = shared.ast.arena.expr(initializer),
                  prop.delegateExpression == nil,
                  prop.explicitBackingField == nil
            else {
                return nil
            }
            return shared.sema.bindings.declSymbols[propDeclID]
        }
    }

    func emitSingletonLateinitSentinels(
        _ memberProperties: [DeclID],
        shared: KIRLoweringSharedContext,
        body: inout KIRLoweringEmitContext
    ) {
        let sema = shared.sema
        let arena = shared.arena
        for propSymbol in lateinitSentinelPropertySymbols(memberProperties, shared: shared) {
            let targetSymbol = sema.symbols.backingFieldSymbol(for: propSymbol) ?? propSymbol
            let propType = sema.symbols.propertyType(for: targetSymbol) ?? sema.types.anyType
            let nullExpr = arena.appendExpr(.null, type: propType)
            body.append(.constValue(result: nullExpr, value: .null))
            let targetRef = arena.appendExpr(.symbolRef(targetSymbol), type: propType)
            body.append(.constValue(result: targetRef, value: .symbolRef(targetSymbol)))
            body.append(.copy(from: nullExpr, to: targetRef))
        }
    }
}

extension KIRLoweringDriver {
    func synthesizeReferencedSyntheticCompanions(
        shared: KIRLoweringSharedContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner

        let synthesisPlan = LeanParser.referencedSyntheticCompanionPlan(
            sema: sema,
            arena: arena,
            interner: interner
        )
        guard !synthesisPlan.isEmpty else { return [] }

        var declIDs: [KIRDeclID] = []

        for planEntry in synthesisPlan {
            let companionSymbol = planEntry.symbol
            guard sema.symbols.symbol(companionSymbol) != nil else { continue }
            let companionType = sema.types.make(.classType(ClassType(
                classSymbol: companionSymbol,
                args: [],
                nullability: .nonNull
            )))

            if planEntry.emitNominalType {
                declIDs.append(arena.appendDecl(.nominalType(KIRNominalType(symbol: companionSymbol))))
            }
            declIDs.append(arena.appendDecl(.global(KIRGlobal(
                symbol: companionSymbol,
                type: companionType
            ))))
            let initializerSymbol = ctx.allocateSyntheticGeneratedSymbol()
            let initializerName = interner.intern("__kk_synthetic_companion_init_\(companionSymbol.rawValue)")
            var body: KIRLoweringEmitContext = [.beginBlock]

            let slotCount = Int64(max(sema.symbols.nominalLayout(for: companionSymbol)?.instanceSizeWords ?? 1, 1))
            let slotCountExpr = arena.appendExpr(.intLiteral(slotCount), type: sema.types.intType)
            body.append(.constValue(result: slotCountExpr, value: .intLiteral(slotCount)))

            let classID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: companionSymbol,
                sema: sema,
                interner: interner
            )
            let classIDExpr = arena.appendExpr(.intLiteral(classID), type: sema.types.intType)
            body.append(.constValue(result: classIDExpr, value: .intLiteral(classID)))

            let singleton = arena.appendTemporary(type: companionType)
            body.append(.call(
                callee: interner.intern("kk_object_new"),
                arguments: [slotCountExpr, classIDExpr],
                result: singleton,
                canThrow: false
            ))
            body.append(.storeGlobal(value: singleton, symbol: companionSymbol))
            body.append(.returnUnit)
            body.append(.endBlock)

            declIDs.append(arena.appendDecl(.function(KIRFunction(
                symbol: initializerSymbol,
                name: initializerName,
                params: [],
                returnType: sema.types.unitType,
                body: body,
                isSuspend: false,
                isInline: false
            ))))
            ctx.registerCompanionInitializer(symbol: initializerSymbol, name: initializerName)
        }

        return declIDs
    }
}

final class KIRLoweringDriver {
    let ctx: KIRLoweringContext

    private(set) lazy var exprLowerer = ExprLowerer(driver: self)
    private(set) lazy var callLowerer = CallLowerer(driver: self)
    private(set) lazy var controlFlowLowerer = ControlFlowLowerer(driver: self)
    private(set) lazy var memberLowerer = MemberLowerer(driver: self)
    private(set) lazy var lambdaLowerer = LambdaLowerer(driver: self)
    private(set) lazy var objectLiteralLowerer = ObjectLiteralLowerer(driver: self)
    private(set) lazy var callSupportLowerer = CallSupportLowerer(driver: self)

    let constantCollector = ConstantCollector(floatingPointComparisonSemantics: .ieee754)

    init(ctx: KIRLoweringContext) {
        self.ctx = ctx
    }

    func lowerExpr(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        exprLowerer.lowerExpr(
            exprID,
            ast: ast,
            sema: sema,
            arena: arena,
            interner: interner,
            propertyConstantInitializers: propertyConstantInitializers,
            instructions: &instructions
        )
    }

    func lowerExpr(
        _ exprID: ExprID,
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        exprLowerer.lowerExpr(
            exprID,
            shared: shared,
            emit: &instructions
        )
    }
}
