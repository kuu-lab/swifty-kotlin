#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testInlineLoweringPreservesResolvedNonInlineOverload() throws {
        let source = """
        inline fun choose(value: Int): Int = value + 1
        fun choose(value: Long): Long = value + 2L
        fun caller() {
            choose(1)
            choose(2L)
        }
        """
        let context = try kirContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let before = try findKIRFunction(named: "caller", in: module, interner: context.interner)
        let calls = before.body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  callee == context.interner.intern("choose") else { return nil }
            return symbol
        }
        #expect(calls.count == 2)
        let sema = try #require(context.sema)
        let regularSymbol = try #require(calls.first {
            sema.symbols.symbol($0)?.flags.contains(.inlineFunction) == false
        })
        let inlineSymbol = try #require(calls.first {
            sema.symbols.symbol($0)?.flags.contains(.inlineFunction) == true
        })

        try InlineLoweringPass().run(module: module, ctx: makeKIRContext(from: context, sema: sema))

        let after = try findKIRFunction(named: "caller", in: module, interner: context.interner)
        let survivingSymbols = after.body.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
            return symbol
        }
        #expect(survivingSymbols.contains(regularSymbol))
        #expect(!survivingSymbols.contains(inlineSymbol))
    }

    @Test(arguments: [false, true])
    func testInlineExpansionPreservesVirtualAndQualifiedSuperMetadata(throughLambda: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let inlineSymbol = SymbolID(rawValue: 2)
        let targetSymbol = SymbolID(rawValue: 3)
        let qualifier = SymbolID(rawValue: 4)
        let paramExpr = arena.appendExpr(.symbolRef(parameter), type: types.anyType)
        let localResult = arena.appendTemporary(type: types.intType)
        let virtualResult = arena.appendTemporary(type: types.intType)
        let localThrown = arena.appendTemporary(type: types.nullableAnyType)
        let inlineFunction = KIRFunction(
            symbol: inlineSymbol, name: interner.intern("forward"),
            params: [KIRParameter(symbol: parameter, type: types.anyType)],
            returnType: types.intType,
            body: [
                .constValue(result: paramExpr, value: .symbolRef(parameter)),
                .call(
                    symbol: targetSymbol, callee: interner.intern("baseValue"),
                    arguments: [paramExpr], result: localResult, canThrow: true,
                    thrownResult: localThrown, isSuperCall: true, qualifiedSuperType: qualifier
                ),
                .virtualCall(
                    symbol: targetSymbol, callee: interner.intern("virtualValue"),
                    receiver: paramExpr, arguments: [localResult], result: virtualResult,
                    canThrow: true, thrownResult: localThrown,
                    dispatch: .itableDynamic(interfaceTypeID: 77, methodSlot: 2)
                ),
                .returnValue(virtualResult),
            ], isSuspend: false, isInline: !throughLambda
        )
        let argument = arena.appendTemporary(type: types.anyType)
        let result = arena.appendTemporary(type: types.intType)
        var target = inlineFunction
        var arguments = [argument]
        if throughLambda {
            let valueParameter = SymbolID(rawValue: 6)
            let blockParameter = SymbolID(rawValue: 7)
            let valueExpr = arena.appendExpr(.symbolRef(valueParameter), type: types.anyType)
            let blockExpr = arena.appendExpr(.symbolRef(blockParameter), type: types.anyType)
            let blockResult = arena.appendTemporary(type: types.intType)
            target = KIRFunction(
                symbol: SymbolID(rawValue: 8), name: interner.intern("applyBlock"),
                params: [
                    KIRParameter(symbol: valueParameter, type: types.anyType),
                    KIRParameter(symbol: blockParameter, type: types.anyType),
                ],
                returnType: types.intType,
                body: [
                    .constValue(result: valueExpr, value: .symbolRef(valueParameter)),
                    .constValue(result: blockExpr, value: .symbolRef(blockParameter)),
                    .call(
                        callee: interner.intern(RuntimeCall.functionInvoke.name),
                        arguments: [blockExpr, valueExpr], result: blockResult,
                        canThrow: true
                    ),
                    .returnValue(blockResult),
                ], isSuspend: false, isInline: true
            )
            let lambdaRef = arena.appendExpr(.symbolRef(inlineSymbol), type: types.anyType)
            arguments.append(lambdaRef)
            _ = arena.appendDecl(.function(target))
        }
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 5), name: interner.intern("caller"), params: [],
            returnType: types.intType,
            body: [
                .call(
                    symbol: target.symbol, callee: target.name, arguments: arguments,
                    result: result, canThrow: true
                ),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let callerID = arena.appendDecl(.function(caller))
        _ = arena.appendDecl(.function(inlineFunction))
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)

        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))

        let lowered = try requireTestValue(arena.decl(callerID)?.function, "Missing expanded caller")
        let superCall = try #require(lowered.body.first {
            guard case let .call(_, _, _, _, _, _, isSuperCall, _) = $0 else { return false }
            return isSuperCall
        })
        guard case let .call(symbol, callee, arguments, returned, canThrow, thrown, isSuper, superType) = superCall else {
            Issue.record("Missing expanded super call")
            return
        }
        #expect(symbol == targetSymbol && callee == interner.intern("baseValue"))
        #expect(arguments == [argument])
        #expect(isSuper)
        #expect(superType == qualifier)
        #expect(canThrow && thrown != nil && thrown != localThrown)
        #expect(returned != localResult && returned.flatMap(arena.exprType) == types.intType)

        let virtualCall = try #require(lowered.body.first { if case .virtualCall = $0 { true } else { false } })
        guard case let .virtualCall(virtualSymbol, virtualName, receiver, virtualArgs, _, virtualCanThrow, virtualThrown, dispatch) = virtualCall else {
            Issue.record("Missing expanded virtual call")
            return
        }
        #expect(virtualSymbol == targetSymbol && virtualName == interner.intern("virtualValue"))
        let expandedResult = try #require(returned)
        #expect(receiver == argument && virtualArgs == [expandedResult])
        #expect(virtualCanThrow && virtualThrown == thrown)
        #expect(dispatch == .itableDynamic(interfaceTypeID: 77, methodSlot: 2))
    }

    @Test
    func testSourceInlinePreservesQualifiedSuperTarget() throws {
        let source = """
        interface Left { fun value(): String = "left" }
        interface Right { fun value(): String = "right" }
        class Both : Left, Right {
            private inline fun inlineLeft(): String = super<Left>.value()
            override fun value(): String = super<Right>.value()
            fun throughInline(): String = inlineLeft()
        }
        """
        let context = try kirContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let left = try #require(context.symbol("Left"))
        let before = try findKIRFunction(named: "inlineLeft", in: module, interner: context.interner)
        #expect(before.body.contains {
            guard case let .call(_, _, _, _, _, _, isSuper, superType) = $0 else { return false }
            return isSuper && superType == left
        })

        try InlineLoweringPass().run(module: module, ctx: makeKIRContext(from: context, sema: sema))

        let expanded = try findKIRFunction(named: "throughInline", in: module, interner: context.interner)
        #expect(expanded.body.contains {
            guard case let .call(_, _, _, _, _, _, isSuper, superType) = $0 else { return false }
            return isSuper && superType == left
        })
    }

    @Test
    func testNestedInlineLabelRelocationIsDeterministicAndCollisionFree() throws {
        func expand() throws -> [KIRInstruction] {
            let interner = StringInterner()
            let arena = KIRArena()
            let types = TypeSystem()
            let leafSymbol = SymbolID(rawValue: 1)
            let middleSymbol = SymbolID(rawValue: 2)
            let value = arena.appendExpr(.intLiteral(42), type: types.intType)
            let leaf = KIRFunction(
                symbol: leafSymbol, name: interner.intern("leaf"), params: [],
                returnType: types.intType,
                body: [.label(10), .constValue(result: value, value: .intLiteral(42)), .jump(20), .label(20), .returnValue(value)],
                isSuspend: false, isInline: true
            )
            let middleResult = arena.appendTemporary(type: types.intType)
            let middle = KIRFunction(
                symbol: middleSymbol, name: interner.intern("middle"), params: [],
                returnType: types.intType,
                body: [
                    .label(10),
                    .call(symbol: leafSymbol, callee: leaf.name, arguments: [], result: middleResult, canThrow: false),
                    .returnValue(middleResult),
                ], isSuspend: false, isInline: true
            )
            let firstResult = arena.appendTemporary(type: types.intType)
            let secondResult = arena.appendTemporary(type: types.intType)
            let caller = KIRFunction(
                symbol: SymbolID(rawValue: 3), name: interner.intern("caller"), params: [],
                returnType: types.intType,
                body: [
                    .label(10),
                    .call(symbol: middleSymbol, callee: middle.name, arguments: [], result: firstResult, canThrow: false),
                    .call(symbol: middleSymbol, callee: middle.name, arguments: [], result: secondResult, canThrow: false),
                    .returnValue(secondResult),
                ], isSuspend: false, isInline: false
            )
            let callerID = arena.appendDecl(.function(caller))
            _ = arena.appendDecl(.function(middle))
            _ = arena.appendDecl(.function(leaf))
            let module = KIRModule(files: [], arena: arena)
            let context = makeCompilationContext(inputs: [], includeStdlib: false)
            try InlineLoweringPass().run(module: module, ctx: KIRContext(
                diagnostics: context.diagnostics, options: context.options, interner: interner
            ))
            guard case let .function(lowered) = arena.decl(callerID) else {
                Issue.record("Missing expanded caller")
                return []
            }
            #expect(!lowered.body.contains { if case .call = $0 { true } else { false } })
            let labels = lowered.body.compactMap { instruction -> Int32? in
                guard case let .label(label) = instruction else { return nil }
                return label
            }
            let targets = lowered.body.compactMap { instruction -> Int32? in
                guard case let .jump(target) = instruction else { return nil }
                return target
            }
            #expect(labels.count > 1 && Set(labels).count == labels.count)
            #expect(Set(targets).isSubset(of: Set(labels)))
            return lowered.body
        }

        let first = try expand()
        let second = try expand()
        #expect(first == second)
    }

    @Test
    func testDirectLambdaInvokeAndInlineCallDoNotReuseLabelIDs() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()

        let lambdaSymbol = SymbolID(rawValue: 1)
        let inlineSymbol = SymbolID(rawValue: 2)
        let invokeCallee = interner.intern(RuntimeCall.functionInvoke.name)

        func branchingBody(
            param: KIRExprID,
            zero: KIRExprID,
            label: Int32
        ) -> [KIRInstruction] {
            [
                .constValue(result: zero, value: .intLiteral(0)),
                .jumpIfEqual(lhs: param, rhs: zero, target: label),
                .returnValue(param),
                .label(label),
                .returnValue(zero),
            ]
        }

        let lambdaParam = arena.appendTemporary(type: types.intType)
        let lambdaZero = arena.appendExpr(.intLiteral(0), type: types.intType)
        let lambda = KIRFunction(
            symbol: lambdaSymbol,
            name: interner.intern("capturedLambda"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 11), type: types.intType)],
            returnType: types.intType,
            body: branchingBody(param: lambdaParam, zero: lambdaZero, label: 10001),
            isSuspend: false,
            isInline: false
        )

        let inlineParam = arena.appendTemporary(type: types.intType)
        let inlineZero = arena.appendExpr(.intLiteral(0), type: types.intType)
        let inlineCallee = KIRFunction(
            symbol: inlineSymbol,
            name: interner.intern("twice"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 12), type: types.intType)],
            returnType: types.intType,
            body: branchingBody(param: inlineParam, zero: inlineZero, label: 10001),
            isSuspend: false,
            isInline: true
        )

        // The caller's own label puts both numbering spaces at the same
        // starting point, which is what the real pipeline produces: every
        // label `ControlFlowLowerer` emits sits at 10000 or above.
        let argument = arena.appendExpr(.intLiteral(7), type: types.intType)
        let lambdaRef = arena.appendExpr(.symbolRef(lambdaSymbol), type: types.intType)
        let lambdaResult = arena.appendTemporary(type: types.intType)
        let inlineResult = arena.appendTemporary(type: types.intType)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 3),
            name: interner.intern("caller"),
            params: [],
            returnType: types.intType,
            body: [
                .label(10000),
                .constValue(result: argument, value: .intLiteral(7)),
                .constValue(result: lambdaRef, value: .symbolRef(lambdaSymbol)),
                .call(
                    callee: invokeCallee,
                    arguments: [lambdaRef, argument], result: lambdaResult,
                    canThrow: false
                ),
                .call(
                    symbol: inlineSymbol, callee: inlineCallee.name,
                    arguments: [argument], result: inlineResult,
                    canThrow: false
                ),
                .returnValue(inlineResult),
            ],
            isSuspend: false,
            isInline: false
        )

        let callerID = arena.appendDecl(.function(caller))
        _ = arena.appendDecl(.function(inlineCallee))
        _ = arena.appendDecl(.function(lambda))
        let module = KIRModule(files: [], arena: arena)
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        try InlineLoweringPass().run(module: module, ctx: KIRContext(
            diagnostics: context.diagnostics, options: context.options, interner: interner
        ))

        guard case let .function(lowered) = arena.decl(callerID) else {
            Issue.record("Missing expanded caller")
            return
        }
        #expect(!lowered.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == invokeCallee || callee == inlineCallee.name
        })

        let definedLabels = lowered.body.compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        }
        let referencedLabels = lowered.body.flatMap { KIRLabelRelocation.labelIDs(of: $0) }
        #expect(definedLabels.count >= 4)
        #expect(Set(definedLabels).count == definedLabels.count)
        #expect(Set(referencedLabels).isSubset(of: Set(definedLabels)))
        #expect(definedLabels.filter { $0 == 10000 }.count == 1)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func ownedNonLocalReturnStopsBeforeCallerCleanup() {
        let arena = KIRArena()
        let types = TypeSystem()
        let function = SymbolID(rawValue: 200)
        let value = arena.appendExpr(.intLiteral(42), type: types.intType)
        let result = arena.appendTemporary(type: types.intType)
        let callerCleanup = arena.appendTemporary()
        let cleanup = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .beginNonLocalReturnScope(value: callerCleanup, target: 10),
            .beginNonLocalReturnScope(value: result, target: 20, function: .function(function)),
            .beginNonLocalReturnScope(value: cleanup, target: 30),
            .nonLocalReturn(value, target: .function(function)),
            .endNonLocalReturnScope, .label(30), .resumeNonLocalReturn(cleanup),
            .endNonLocalReturnScope, .label(20),
            .endNonLocalReturnScope, .label(10), .resumeNonLocalReturn(callerCleanup),
            .returnUnit,
        ]
        let lowered = InlineLoweringPass().resolveNonLocalReturnScopes(
            body, locations: [], arena: arena, unitType: types.unitType, returnType: types.unitType
        )
        #expect(lowered.body == [
            .copy(from: value, to: cleanup), .jump(30), .label(30),
            .copy(from: cleanup, to: result), .jump(20), .label(20), .label(10), .returnUnit,
        ])
        #expect(arena.exprType(cleanup) == types.intType)
    }

    @Test
    func nonLocalReturnScopesRouteInnermostCleanupThenOuterCleanup() {
        let arena = KIRArena()
        let types = TypeSystem()
        let value = arena.appendExpr(.intLiteral(31), type: types.intType)
        let inner = arena.appendTemporary()
        let outer = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .beginNonLocalReturnScope(value: outer, target: 10),
            .beginNonLocalReturnScope(value: inner, target: 20),
            .nonLocalReturn(value),
            .endNonLocalReturnScope,
            .label(20),
            .resumeNonLocalReturn(inner),
            .endNonLocalReturnScope,
            .label(10),
            .resumeNonLocalReturn(outer),
        ]
        let lowered = InlineLoweringPass().resolveNonLocalReturnScopes(
            body, locations: Array(repeating: nil, count: body.count),
            arena: arena, unitType: types.unitType
        )
        #expect(lowered.body == [
            .copy(from: value, to: inner), .jump(20), .label(20),
            .copy(from: inner, to: outer), .jump(10), .label(10), .returnValue(outer),
        ])
        #expect(lowered.locations.count == lowered.body.count)
    }

    @Test
    func inlineNonLocalReturnRunsCallerFinallyThroughContinuation() throws {
        let context = try loweringContext(from: """
        inline fun once(block: () -> Unit) { block() }
        fun escape(): Int {
            try { once { return 31 } } finally { println("outer-finally") }
            return -1
        }
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let escape = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            if case let .function(function) = declaration { return function }
            return nil
        }.first {
            $0.name == context.interner.intern("escape")
        })
        #expect(extractCallees(from: escape.body, interner: context.interner).contains("println"))
        #expect(!escape.body.contains { instruction in
            switch instruction {
            case .nonLocalReturn, .beginNonLocalReturnScope, .endNonLocalReturnScope, .resumeNonLocalReturn,
                 .beginFinallyCleanup, .endFinallyCleanup:
                return true
            default: return false
            }
        })
        #expect(escape.body.contains { if case .jump = $0 { return true }; return false })
    }

    @Test
    func nonLocalReturnFromEagerCleanupSkipsItsOwnFinally() {
        let arena = KIRArena()
        let types = TypeSystem()
        let value = arena.appendExpr(.intLiteral(31), type: types.intType)
        let inner = arena.appendTemporary()
        let outer = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .beginNonLocalReturnScope(value: outer, target: 10),
            .beginNonLocalReturnScope(value: inner, target: 20),
            .beginFinallyCleanup(skipping: 1), .nonLocalReturn(value), .endFinallyCleanup,
            .endNonLocalReturnScope, .label(20), .resumeNonLocalReturn(inner),
            .endNonLocalReturnScope, .label(10), .resumeNonLocalReturn(outer),
        ]
        let lowered = InlineLoweringPass().resolveNonLocalReturnScopes(
            body, locations: [], arena: arena, unitType: types.unitType
        )
        #expect(lowered.body == [
            .copy(from: value, to: outer), .jump(10), .label(20), .label(10), .returnValue(outer),
        ])
        #expect(arena.exprType(outer) == types.intType)
    }

    @Test
    func cleanupSlotUsesCallerReturnTypeAndUnusedContinuationsDisappear() {
        let arena = KIRArena()
        let types = TypeSystem()
        let value = arena.appendExpr(.doubleLiteral(1.25), type: types.doubleType)
        let slot = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .beginNonLocalReturnScope(value: slot, target: 10), .nonLocalReturn(value),
            .endNonLocalReturnScope, .label(10), .resumeNonLocalReturn(slot),
        ]
        let lowered = InlineLoweringPass().resolveNonLocalReturnScopes(
            body, locations: [], arena: arena, unitType: types.unitType, returnType: types.doubleType
        )
        #expect(arena.exprType(slot) == types.doubleType)
        #expect(lowered.body.last == .returnValue(slot))
        let unused = InlineLoweringPass().resolveNonLocalReturnScopes(
            body.filter { if case .nonLocalReturn = $0 { return false }; return true },
            locations: [], arena: arena, unitType: types.unitType, returnType: types.doubleType
        )
        #expect(unused.body == [.label(10)])
    }

    @Test
    func finallyScopesAreResolvedWithoutAnyInlineFunctions() throws {
        let context = try loweringContext(from: """
        fun escape(): Int {
            try { return 31 } finally { println("ordinary-finally") }
        }
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError)
        #expect(context.kir?.arena.declarations.allSatisfy { declaration in
            guard case let .function(function) = declaration else { return true }
            return !function.body.contains { instruction in
                switch instruction {
                case .beginNonLocalReturnScope, .endNonLocalReturnScope, .resumeNonLocalReturn,
                     .beginFinallyCleanup, .endFinallyCleanup: return true
                default: return false
                }
            }
        } == true)
    }
}
#endif
