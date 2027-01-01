#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KIRModelsBehaviorTests {
    @Test func testArenaAppendLookupTransformAndModuleDerivedCounts() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let symA = symbols.define(
            kind: .function,
            name: interner.intern("alpha"),
            fqName: [interner.intern("pkg"), interner.intern("alpha")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let symB = symbols.define(
            kind: .function,
            name: interner.intern("beta"),
            fqName: [interner.intern("pkg"), interner.intern("beta")],
            declSite: nil,
            visibility: .public,
            flags: []
        )

        let arena = KIRArena()
        let expr0 = arena.appendExpr(.intLiteral(10), type: intType)
        let expr1 = arena.appendExpr(.boolLiteral(true))
        let expr2 = arena.appendExpr(.stringLiteral(interner.intern("hi")))
        let expr3 = arena.appendExpr(.symbolRef(symA))
        let expr4 = arena.appendExpr(.temporary(4))
        let expr5 = arena.appendExpr(.unit)
        let expr6 = arena.appendTemporary(type: intType)

        let fnA = KIRFunction(
            symbol: symA,
            name: interner.intern("alpha"),
            params: [KIRParameter(symbol: symA, type: types.anyType)],
            returnType: types.anyType,
            body: [
                .nop,
                .beginBlock,
                .label(100),
                .constValue(result: expr0, value: .intLiteral(10)),
                .constValue(result: expr1, value: .boolLiteral(true)),
                .constValue(result: expr2, value: .stringLiteral(interner.intern("txt"))),
                .constValue(result: expr3, value: .symbolRef(symB)),
                .constValue(result: expr4, value: .temporary(4)),
                .constValue(result: expr5, value: .unit),
                .binary(op: .add, lhs: expr0, rhs: expr0, result: expr4),
                .jumpIfEqual(lhs: expr0, rhs: expr1, target: 101),
                .jump(101),
                .label(101),
                .call(symbol: symB, callee: interner.intern("beta"), arguments: [expr0], result: expr4, canThrow: false),
                .returnIfEqual(lhs: expr0, rhs: expr1),
                .returnValue(expr4),
                .endBlock,
            ],
            isSuspend: false,
            isInline: true
        )
        let fnB = KIRFunction(
            symbol: symB,
            name: interner.intern("beta"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: true,
            isInline: false
        )

        let declFnA = arena.appendDecl(.function(fnA))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: symA, type: types.anyType)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: symB)))
        _ = arena.appendDecl(.function(fnB))

        #expect(arena.decl(declFnA) != nil)
        #expect(arena.decl(KIRDeclID(rawValue: -1)) == nil)
        #expect(arena.decl(KIRDeclID(rawValue: 999)) == nil)
        #expect(arena.expr(expr0) == .intLiteral(10))
        #expect(arena.exprType(expr0) == intType)
        #expect(expr6.rawValue == 6)
        #expect(arena.expr(expr6) == .temporary(6))
        #expect(arena.exprType(expr6) == intType)
        arena.setExprType(types.unitType, for: expr5)
        #expect(arena.exprType(expr5) == types.unitType)
        #expect(arena.expr(KIRExprID(rawValue: -1)) == nil)
        #expect(arena.expr(KIRExprID(rawValue: 999)) == nil)

        arena.transformFunctions { fn in
            var copy = fn
            copy.body.append(.nop)
            return copy
        }

        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declFnA])], arena: arena)
        #expect(module.functionCount == 2)
        #expect(module.symbolCount == 2)

        module.recordLowering("NormalizeBlocks")
        module.recordLowering("OperatorLowering")
        let dump = module.dump(interner: interner, symbols: symbols)

        #expect(dump.contains("function #\(symA.rawValue) alpha"))
        #expect(dump.contains("global"))
        #expect(dump.contains("type beta"))
        #expect(dump.contains("const r"))
        #expect(dump.contains("binary add"))
        #expect(dump.contains("label L100"))
        #expect(dump.contains("jumpIfEqual"))
        #expect(dump.contains("jump L101"))
        #expect(dump.contains("call beta"))
        #expect(dump.contains("returnIfEqual"))
        #expect(dump.contains("return r"))
        #expect(dump.contains("lowerings: NormalizeBlocks, OperatorLowering"))
    }

    /// `function(for:)` answers through a lazily built symbol index instead
    /// of scanning every declaration (KUU-1129: lowering passes queried it
    /// hundreds of thousands of times against ~8K stdlib decls). These pin
    /// the observable contract the scan provided: first-occurrence wins on
    /// duplicate symbols, misses for non-function or absent symbols, picks
    /// up functions appended after the index was built, and stays correct
    /// when a transform changes a function's symbol.
    @Test func testFunctionForSymbolIndexMatchesScanSemantics() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        func makeSymbol(_ name: String) -> SymbolID {
            symbols.define(
                kind: .function,
                name: interner.intern(name),
                fqName: [interner.intern("pkg"), interner.intern(name)],
                declSite: nil,
                visibility: .public,
                flags: []
            )
        }
        func makeFunction(symbol: SymbolID, name: String, marker: Int32) -> KIRFunction {
            KIRFunction(
                symbol: symbol,
                name: interner.intern(name),
                params: [],
                returnType: types.unitType,
                body: [.constValue(result: KIRExprID(rawValue: marker), value: .intLiteral(1)), .returnUnit],
                isSuspend: false,
                isInline: false
            )
        }

        let symA = makeSymbol("alpha")
        let symDup = makeSymbol("dup")
        let symGlobal = makeSymbol("glob")
        let symLate = makeSymbol("late")
        let symRenamed = makeSymbol("renamed")
        let symMissing = makeSymbol("missing")

        let arena = KIRArena()
        _ = arena.appendDecl(.function(makeFunction(symbol: symA, name: "alpha", marker: 0)))
        _ = arena.appendDecl(.function(makeFunction(symbol: symDup, name: "dup_first", marker: 1)))
        _ = arena.appendDecl(.function(makeFunction(symbol: symDup, name: "dup_second", marker: 2)))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: symGlobal, type: types.anyType)))

        // Force the index build, then exercise it.
        #expect(arena.function(for: symA)?.name == interner.intern("alpha"))
        // First occurrence wins, matching the old linear scan order.
        #expect(arena.function(for: symDup)?.name == interner.intern("dup_first"))
        // A symbol attached only to a non-function decl misses.
        #expect(arena.function(for: symGlobal) == nil)
        // A symbol with no decl at all misses.
        #expect(arena.function(for: symMissing) == nil)

        // Appends after the index was built must still resolve.
        _ = arena.appendDecl(.function(makeFunction(symbol: symLate, name: "late", marker: 3)))
        #expect(arena.function(for: symLate)?.name == interner.intern("late"))

        // A transform that changes a symbol invalidates the index.
        arena.transformFunctions { function in
            guard function.name == interner.intern("alpha") else {
                return function
            }
            return KIRFunction(
                symbol: symRenamed,
                name: function.name,
                params: function.params,
                returnType: function.returnType,
                body: function.body,
                isSuspend: function.isSuspend,
                isInline: function.isInline
            )
        }
        #expect(arena.function(for: symA) == nil)
        #expect(arena.function(for: symRenamed)?.name == interner.intern("alpha"))
        // Unrelated lookups keep working after invalidation.
        #expect(arena.function(for: symDup)?.name == interner.intern("dup_first"))
    }
}

@Suite
struct KIRLoweringContextTests {
    let ctx = KIRLoweringContext()

    @Test func testSaveScopeReturnsSnapshotOfCurrentState() {
        ctx.localValuesBySymbol[SymbolID(rawValue: 1)] = KIRExprID(rawValue: 10)
        ctx.currentImplicitReceiverExprID = KIRExprID(rawValue: 5)
        ctx.currentImplicitReceiverSymbol = SymbolID(rawValue: 2)
        ctx.loopControlStack = [(continueLabel: 100, breakLabel: 200, name: nil)]
        ctx.nextLoopLabel = 20000

        let snapshot = ctx.saveScope()

        #expect(snapshot.localValuesBySymbol[SymbolID(rawValue: 1)] == KIRExprID(rawValue: 10))
        #expect(snapshot.currentImplicitReceiverExprID == KIRExprID(rawValue: 5))
        #expect(snapshot.currentImplicitReceiverSymbol == SymbolID(rawValue: 2))
        #expect(snapshot.loopControlStack.count == 1)
        #expect(snapshot.loopControlStack[0].continueLabel == 100)
        #expect(snapshot.loopControlStack[0].breakLabel == 200)
        #expect(snapshot.loopControlStack[0].name == nil)
        #expect(snapshot.nextLoopLabel == 20000)
    }

    @Test func testRestoreScopeRevertsAllScopeProperties() {
        let snapshot = ctx.saveScope()
        ctx.localValuesBySymbol[SymbolID(rawValue: 99)] = KIRExprID(rawValue: 99)
        ctx.currentImplicitReceiverExprID = KIRExprID(rawValue: 7)
        ctx.currentImplicitReceiverSymbol = SymbolID(rawValue: 3)
        ctx.loopControlStack = [(continueLabel: 1, breakLabel: 2, name: nil)]
        ctx.nextLoopLabel = 50000

        ctx.restoreScope(snapshot)

        #expect(ctx.localValuesBySymbol.isEmpty)
        #expect(ctx.currentImplicitReceiverExprID == nil)
        #expect(ctx.currentImplicitReceiverSymbol == nil)
        #expect(ctx.loopControlStack.isEmpty)
        #expect(ctx.nextLoopLabel == 10000)
    }

    @Test func testRestoreScopePreservesSnapshotValues() {
        ctx.localValuesBySymbol[SymbolID(rawValue: 1)] = KIRExprID(rawValue: 42)
        ctx.nextLoopLabel = 15000
        let snapshot = ctx.saveScope()

        ctx.resetScopeForFunction()
        #expect(ctx.localValuesBySymbol.isEmpty)

        ctx.restoreScope(snapshot)
        #expect(ctx.localValuesBySymbol[SymbolID(rawValue: 1)] == KIRExprID(rawValue: 42))
        #expect(ctx.nextLoopLabel == 15000)
    }

    @Test func testWithNewScopeResetsAndRestoresAfterBlock() {
        ctx.localValuesBySymbol[SymbolID(rawValue: 5)] = KIRExprID(rawValue: 5)
        ctx.nextLoopLabel = 20000

        ctx.withNewScope {
            #expect(ctx.localValuesBySymbol.isEmpty, "Scope inside block should be reset")
            #expect(ctx.nextLoopLabel == 10000, "Label should reset inside block")
            ctx.localValuesBySymbol[SymbolID(rawValue: 9)] = KIRExprID(rawValue: 9)
        }

        #expect(ctx.localValuesBySymbol[SymbolID(rawValue: 5)] == KIRExprID(rawValue: 5),
                       "Original localValues should be restored")
        #expect(ctx.localValuesBySymbol[SymbolID(rawValue: 9)] == nil, "Inner scope changes should not leak")
        #expect(ctx.nextLoopLabel == 20000, "Label should be restored after block")
    }

    @Test func memberAccessorPreservesEnclosingReceiverAndFunctionOnReturn() {
        let fixture = makeKIRDirectLoweringFixture()
        let outer = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Outer"])
        let outerFunction = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Outer", "create"])
        let inner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Inner"])
        let property = defineSemanticSymbol(in: fixture, kind: .property, fqName: ["Inner", "value"])
        fixture.symbols.setParentSymbol(inner, for: property)
        let outerType = fixture.types.make(
            .classType(ClassType(classSymbol: outer, args: [], nullability: .nonNull))
        )
        let receiver = fixture.kirArena.appendExpr(.symbolRef(outer), type: outerType)
        let scope = fixture.driver.ctx
        scope.setImplicitReceiver(symbol: outer, exprID: receiver)
        scope.setCurrentFunctionSymbol(outerFunction)
        scope.setLocalValue(receiver, for: outer)
        scope.nextLoopLabel = 23000

        var declarations: [KIRDeclID] = []
        for kind in [PropertyAccessorKind.getter, .setter] {
            fixture.driver.memberLowerer.lowerAccessorBody(
                accessorBody: .unit, propertySymbol: property, propertyType: fixture.types.unitType,
                accessorKind: kind, setterParamName: nil, shared: fixture.makeShared(),
                allDecls: &declarations
            )
            #expect(scope.activeImplicitReceiverSymbol() == outer)
            #expect(scope.activeImplicitReceiverExprID() == receiver)
            #expect(scope.currentFunctionSymbol == outerFunction)
            #expect(scope.localValue(for: outer) == receiver)
            #expect(scope.nextLoopLabel == 23000)
        }
        #expect(declarations.compactMap { fixture.kirArena.decl($0) }.compactMap { declaration -> SymbolID? in
            guard case let .function(function) = declaration else { return nil }
            return function.symbol
        } == [
            SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property),
            SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property),
        ])
    }

    @Test func testNestedWithNewScopeRestoresCorrectly() {
        ctx.nextLoopLabel = 30000

        ctx.withNewScope {
            #expect(ctx.nextLoopLabel == 10000)
            ctx.nextLoopLabel = 40000

            ctx.withNewScope {
                #expect(ctx.nextLoopLabel == 10000)
            }

            #expect(ctx.nextLoopLabel == 40000, "Inner withNewScope should restore to outer value")
        }

        #expect(ctx.nextLoopLabel == 30000, "Outer withNewScope should restore to original value")
    }

    @Test func testWithNewScopeRethrowsErrors() throws {
        struct TestError: Error {}
        #expect(throws: (any Error).self) {
            try ctx.withNewScope { throw TestError() }
        }
    }

    @Test func testResetScopeForFunctionClearsAllScopeProperties() {
        ctx.localValuesBySymbol[SymbolID(rawValue: 1)] = KIRExprID(rawValue: 1)
        ctx.currentImplicitReceiverExprID = KIRExprID(rawValue: 3)
        ctx.currentImplicitReceiverSymbol = SymbolID(rawValue: 2)
        ctx.loopControlStack = [(continueLabel: 10, breakLabel: 20, name: nil), (continueLabel: 30, breakLabel: 40, name: nil)]
        ctx.nextLoopLabel = 99999

        ctx.resetScopeForFunction()

        #expect(ctx.localValuesBySymbol.isEmpty)
        #expect(ctx.currentImplicitReceiverExprID == nil)
        #expect(ctx.currentImplicitReceiverSymbol == nil)
        #expect(ctx.loopControlStack.isEmpty)
        #expect(ctx.nextLoopLabel == 10000)
    }

    @Test func testMakeLoopLabelIncrements() {
        let first = ctx.makeLoopLabel()
        let second = ctx.makeLoopLabel()
        let third = ctx.makeLoopLabel()
        #expect(first == 10000)
        #expect(second == 10001)
        #expect(third == 10002)
    }

    @Test func testMakeLoopLabelResetsAfterResetScope() {
        _ = ctx.makeLoopLabel()
        _ = ctx.makeLoopLabel()
        #expect(ctx.nextLoopLabel == 10002)

        ctx.resetScopeForFunction()
        #expect(ctx.makeLoopLabel() == 10000)
    }

    @Test func testLabelAllocationInsideWithNewScopeResetsTo10000() {
        _ = ctx.makeLoopLabel()
        _ = ctx.makeLoopLabel()

        var labelInsideScope: Int32 = -1
        ctx.withNewScope {
            labelInsideScope = ctx.makeLoopLabel()
        }

        #expect(labelInsideScope == 10000, "Labels inside withNewScope should start at 10000")
        #expect(ctx.nextLoopLabel == 10002, "Labels should be restored after withNewScope")
    }

    @Test func testBeginCallableLoweringScopeClearsPendingDecls() {
        ctx.pendingGeneratedCallableDeclIDs = [KIRDeclID(rawValue: 1), KIRDeclID(rawValue: 2)]
        ctx.beginCallableLoweringScope()
        #expect(ctx.pendingGeneratedCallableDeclIDs.isEmpty)
    }

    @Test func testDrainGeneratedCallableDeclsReturnsAndClears() {
        ctx.pendingGeneratedCallableDeclIDs = [KIRDeclID(rawValue: 10), KIRDeclID(rawValue: 20)]
        let drained = ctx.drainGeneratedCallableDecls()
        #expect(drained.map(\.rawValue) == [10, 20])
        #expect(ctx.pendingGeneratedCallableDeclIDs.isEmpty)

        ctx.appendGeneratedCallableDecl(KIRDeclID(rawValue: 30))
        ctx.appendGeneratedCallableDecls([])
        ctx.appendGeneratedCallableDecls([KIRDeclID(rawValue: 40), KIRDeclID(rawValue: 30)])
        ctx.appendGeneratedCallableDecl(KIRDeclID(rawValue: 50))
        #expect(ctx.drainGeneratedCallableDecls().map(\.rawValue) == [30, 40, 30, 50])
        #expect(ctx.pendingGeneratedCallableDeclIDs.isEmpty)
    }

    @Test func testDrainGeneratedCallableDeclsReturnsEmptyWhenNothingPending() {
        let drained = ctx.drainGeneratedCallableDecls()
        #expect(drained.isEmpty)
    }

    @Test func testRegisterCallableValueStoresInfo() {
        let interner = StringInterner()
        let exprID = KIRExprID(rawValue: 7)
        let symbol = SymbolID(rawValue: 3)
        let callee = interner.intern("myLambda")
        let captureArgs = [KIRExprID(rawValue: 1), KIRExprID(rawValue: 2)]

        ctx.registerCallableValue(exprID, symbol: symbol, callee: callee, captureArguments: captureArgs)

        let info = ctx.callableValueInfoByExprID[exprID]
        #expect(info != nil)
        #expect(info?.symbol == symbol)
        #expect(info?.callee == callee)
        #expect(info?.captureArguments == captureArgs)
    }

    @Test func testRegisterCallableValueOverwritesPrevious() {
        let interner = StringInterner()
        let exprID = KIRExprID(rawValue: 7)
        let callee1 = interner.intern("first")
        let callee2 = interner.intern("second")

        ctx.registerCallableValue(exprID, symbol: SymbolID(rawValue: 1), callee: callee1, captureArguments: [])
        ctx.registerCallableValue(exprID, symbol: SymbolID(rawValue: 2), callee: callee2, captureArguments: [])

        #expect(ctx.callableValueInfoByExprID[exprID]?.callee == callee2)
    }

    @Test func testSyntheticLambdaSymbolReturnsSameIDForSameExprID() {
        let semaModule = makeSemaModule().ctx
        ctx.initializeSyntheticLambdaSymbolAllocator(sema: semaModule)

        let exprID = ExprID(rawValue: 1)
        let id1 = ctx.syntheticLambdaSymbol(for: exprID)
        let id2 = ctx.syntheticLambdaSymbol(for: exprID)

        #expect(id1 == id2)
    }

    @Test func testSyntheticLambdaSymbolReturnsDifferentIDsForDifferentExprIDs() {
        let semaModule = makeSemaModule().ctx
        ctx.initializeSyntheticLambdaSymbolAllocator(sema: semaModule)

        let id1 = ctx.syntheticLambdaSymbol(for: ExprID(rawValue: 1))
        let id2 = ctx.syntheticLambdaSymbol(for: ExprID(rawValue: 2))

        #expect(id1 != id2)
    }

    @Test func testAllocateSyntheticGeneratedSymbolIncrementsSequentially() {
        let semaModule = makeSemaModule().ctx
        ctx.initializeSyntheticLambdaSymbolAllocator(sema: semaModule)
        let base = ctx.nextSyntheticLambdaSymbolRawValue

        let s1 = ctx.allocateSyntheticGeneratedSymbol()
        let s2 = ctx.allocateSyntheticGeneratedSymbol()

        #expect(s1.rawValue == base)
        #expect(s2.rawValue == base - 1)
    }

    @Test func testInitializeSyntheticLambdaSymbolAllocatorUsesAtLeast1() {
        let semaModule = makeSemaModule().ctx
        ctx.initializeSyntheticLambdaSymbolAllocator(sema: semaModule)
        #expect(ctx.nextSyntheticLambdaSymbolRawValue <= -60_000_000)
    }

    @Test func testInitializeSyntheticLambdaSymbolAllocatorBasedOnSymbolCount() {
        let (semaModule, symbols, _, interner) = makeSemaModule()
        // Define a symbol so count > 0
        _ = symbols.define(
            kind: .function,
            name: interner.intern("foo"),
            fqName: [interner.intern("foo")],
            declSite: nil,
            visibility: .public
        )
        ctx.initializeSyntheticLambdaSymbolAllocator(sema: semaModule)
        #expect(ctx.nextSyntheticLambdaSymbolRawValue <= -60_000_000)
    }

    @Test func testResetModuleStateClearsAllModuleLevelCollections() {
        let interner = StringInterner()
        let exprID = KIRExprID(rawValue: 1)
        ctx.pendingGeneratedCallableDeclIDs = [KIRDeclID(rawValue: 1)]
        ctx.registerCallableValue(exprID, symbol: SymbolID(rawValue: 1), callee: interner.intern("x"), captureArguments: [])
        ctx.syntheticLambdaSymbolsByExprID[ExprID(rawValue: 1)] = SymbolID(rawValue: 1)
        ctx.syntheticObjectLiteralSymbolsByExprID[ExprID(rawValue: 2)] = (
            nominalSymbol: SymbolID(rawValue: 2),
            constructorSymbol: SymbolID(rawValue: 3),
            constructorName: interner.intern("Obj")
        )
        ctx.emittedObjectLiteralExprIDs.insert(ExprID(rawValue: 3))

        ctx.resetModuleState()

        #expect(ctx.pendingGeneratedCallableDeclIDs.isEmpty)
        #expect(ctx.callableValueInfoByExprID.isEmpty)
        #expect(ctx.syntheticLambdaSymbolsByExprID.isEmpty)
        #expect(ctx.syntheticObjectLiteralSymbolsByExprID.isEmpty)
        #expect(ctx.emittedObjectLiteralExprIDs.isEmpty)
    }
}
#endif
