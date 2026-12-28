@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

struct InlinePendingCallMetadataTests {
    @Test
    func callMetadataKeepsInstructionOrderAndRelocatesOnlyMarkedAliases() {
        let interner = StringInterner()
        let callee = interner.intern("fixture")
        let first = SymbolID(rawValue: 1)
        let last = SymbolID(rawValue: 2)
        let call = KIRInstruction.call(callee: callee, arguments: [], result: nil, canThrow: false)
        let external = KIRInstruction.jump(KIRExternalLoopJump.marker(for: 7))
        let expansion = InlineExpansion(
            instructions: [call, external, call, .nop, call],
            returnedExpr: nil, hasNonLocalReturn: true, hasNormalReturn: false,
            pendingCalls: [
                4: InlinePendingCall(ancestry: [last], externalLoopAliases: [
                    InlineLoopLabelAliases(labels: [7: 9], needsRelocation: false)
                ]),
                0: InlinePendingCall(ancestry: [first, last], externalLoopAliases: [
                    InlineLoopLabelAliases(labels: [7: 8, 6: 12], needsRelocation: true),
                    InlineLoopLabelAliases(labels: [7: 10], needsRelocation: false)
                ]),
            ]
        )

        let originalCalls = expansion.callsInOrder
        #expect(originalCalls.map(\.ancestry) == [[first, last], [], [last]])
        #expect(originalCalls.map { $0.externalLoopAliases.count } == [2, 0, 1])

        let remappedTargets = expansion.remappingExternalLoopTargets(using: [
            InlineLoopLabelAliases(labels: [7: 18], needsRelocation: false),
            InlineLoopLabelAliases(labels: [7: 19], needsRelocation: false),
        ])
        #expect(remappedTargets.instructions == [call, .jump(KIRExternalLoopJump.marker(for: 18)), call, .nop, call])
        #expect(remappedTargets.callsInOrder.map(\.ancestry) == originalCalls.map(\.ancestry))
        #expect(remappedTargets.callsInOrder[0].externalLoopAliases[0].needsRelocation)

        let relocated = remappedTargets.remappingCallExternalLoopAliases(using: [8: 80, 9: 90, 10: 100])
        #expect(relocated.instructions == remappedTargets.instructions)
        #expect(relocated.hasNonLocalReturn && !relocated.hasNormalReturn)
        let calls = relocated.callsInOrder
        #expect(calls.map(\.ancestry) == [[first, last], [], [last]])
        #expect(calls[0].externalLoopAliases.map(\.labels) == [[7: 80, 6: 12], [7: 10]])
        #expect(calls[0].externalLoopAliases.allSatisfy { !$0.needsRelocation })
        #expect(calls[1].externalLoopAliases.isEmpty)
        #expect(calls[2].externalLoopAliases.first?.labels == [7: 9])
        #expect(expansion.callsInOrder[0].externalLoopAliases[0].labels == [7: 8, 6: 12])
        #expect(expansion.callsInOrder[0].externalLoopAliases[0].needsRelocation)
    }
}

struct InlineParameterRebindingTests {
    enum CopyBack: CaseIterable, Sendable {
        case originalArgument
        case replacement
        case acrossLabel
    }

    @Test(arguments: CopyBack.allCases)
    func copyBackControlsDevirtualizationDuringInlineExpansion(_ copyBack: CopyBack) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let callbackType = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let callback = SymbolID(rawValue: 1)
        let inlineSymbol = SymbolID(rawValue: 2)
        let callerSymbol = SymbolID(rawValue: 3)
        let block = SymbolID(rawValue: 4)
        let nextBlock = SymbolID(rawValue: 5)
        let nextParameter = SymbolID(rawValue: 6)
        let callbackExpr = arena.appendExpr(.symbolRef(callback), type: callbackType)
        let blockExpr = arena.appendExpr(.symbolRef(block), type: callbackType)
        let nextBlockExpr = arena.appendExpr(.symbolRef(nextBlock), type: callbackType)
        let savedBlock = arena.appendTemporary(type: callbackType)
        let inlineResult = arena.appendTemporary(type: types.intType)
        let callerResult = arena.appendTemporary(type: types.intType)
        let lambdaResult = arena.appendExpr(.intLiteral(47), type: types.intType)
        let invoke = LoweringTestRuntime.callee("function_invoke", interner: interner)
        let lambda = KIRFunction(
            symbol: callback, name: interner.intern("callback"), params: [], returnType: types.intType,
            body: [.constValue(result: lambdaResult, value: .intLiteral(47)), .returnValue(lambdaResult)],
            isSuspend: false, isInline: false
        )

        var inlineBody: [KIRInstruction] = [
            .constValue(result: blockExpr, value: .symbolRef(block)),
            .constValue(result: nextBlockExpr, value: .symbolRef(nextBlock)),
            .label(1),
            .copy(from: copyBack == .replacement ? nextBlockExpr : blockExpr, to: savedBlock),
        ]
        if copyBack == .acrossLabel {
            inlineBody.append(.label(2))
        }
        inlineBody += [
            .copy(from: savedBlock, to: blockExpr),
            .call(callee: invoke, arguments: [blockExpr], result: inlineResult, canThrow: false),
            .returnValue(inlineResult),
        ]
        let inline = KIRFunction(
            symbol: inlineSymbol, name: interner.intern("applyBlock"),
            params: [KIRParameter(symbol: block, type: callbackType), KIRParameter(symbol: nextBlock, type: callbackType)],
            returnType: types.intType, body: inlineBody, isSuspend: false, isInline: true, isTailrec: true
        )
        let nextArgument = arena.appendExpr(.symbolRef(nextParameter), type: callbackType)
        let caller = KIRFunction(
            symbol: callerSymbol, name: interner.intern("caller"),
            params: [KIRParameter(symbol: nextParameter, type: callbackType)], returnType: types.intType,
            body: [
                .constValue(result: callbackExpr, value: .symbolRef(callback)),
                .constValue(result: nextArgument, value: .symbolRef(nextParameter)),
                .call(symbol: inline.symbol, callee: inline.name, arguments: [callbackExpr, nextArgument],
                      result: callerResult, canThrow: false),
                .returnValue(callerResult),
            ], isSuspend: false, isInline: false
        )

        let callerID = arena.appendDecl(.function(caller))
        for function in [inline, lambda] {
            _ = arena.appendDecl(.function(function))
        }
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(moduleName: "InlineParameterRebinding", interner: interner)
        try InlineLoweringPass().run(module: module, ctx: context)
        #expect(!context.diagnostics.hasError)

        let lowered = try #require(arena.decl(callerID)?.function)
        let callees = lowered.body.compactMap { instruction -> InternedString? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            return callee
        }
        let hasLambdaBody = lowered.body.contains { instruction in
            if case .constValue(_, .intLiteral(47)) = instruction { return true }
            return false
        }
        #expect(!callees.contains(inline.name))
        #expect(callees.contains(invoke) == (copyBack != .originalArgument))
        #expect(hasLambdaBody == (copyBack == .originalArgument))
    }

}

#if canImport(Testing)
struct InlineCalleeInstructionFactsTests {
    @Test
    func scansConditionalAndLabeledReturnsFromKIR() throws {
        let context = try kirContext(from: """
        inline fun use(block: () -> Int): Int = block()
        fun choose(flag: Boolean): Int {
            return use chooser@{
                var localResult = 0
                if (flag) {
                    localResult = 11
                    return@chooser localResult
                } else {
                    localResult = 12
                }
                if (localResult == 12) return@chooser 13
                localResult
            }
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let lambdas = try findKIRLambdaFunctions(in: context)
        let lambda = try #require(lambdas.first { function in
            function.body.contains { if case .jumpIfEqual = $0 { return true }; return false }
        })
        let facts = InlineCalleeFacts(function: lambda, sema: context.sema)
        #expect(lambda.body.contains { if case .jumpIfEqual = $0 { return true }; return false })
        #expect(lambda.body.contains { if case .label = $0 { return true }; return false })
        #expect(facts.inlineReturnCount == 3)
        #expect(facts.hasValueReturn)
        #expect(!facts.mergeSlotExprs.isEmpty)
        #expect(findAllKIRFunctions(in: module).contains { $0.symbol == lambda.symbol })
    }

    @Test
    func countsMergeWritesAndOwnFunctionNonLocalReturnsInLean() {
        let interner = StringInterner()
        let types = TypeSystem()
        let functionSymbol = SymbolID(rawValue: 40)
        let otherFunction = SymbolID(rawValue: 41)
        let mergeSlot = KIRExprID(rawValue: 20)
        let lhs = KIRExprID(rawValue: 21)
        let rhs = KIRExprID(rawValue: 22)
        let function = KIRFunction(
            symbol: functionSymbol,
            name: interner.intern("facts"),
            params: [],
            returnType: types.intType,
            body: [
                .copy(from: lhs, to: mergeSlot),
                .call(callee: interner.intern("call"), arguments: [], result: mergeSlot, canThrow: false),
                .virtualCall(
                    callee: interner.intern("virtualCall"), receiver: lhs, arguments: [],
                    result: mergeSlot, canThrow: false, dispatch: .vtable(slot: 0)
                ),
                .binary(op: .add, lhs: lhs, rhs: rhs, result: mergeSlot),
                .unary(op: .unaryMinus, operand: lhs, result: mergeSlot),
                .constValue(result: mergeSlot, value: .intLiteral(1)),
                .nullAssert(operand: lhs, result: mergeSlot),
                .loadGlobal(result: mergeSlot, symbol: otherFunction),
                .jumpIfEqual(lhs: lhs, rhs: rhs, target: 7),
                .returnValue(lhs),
                .label(7),
                .nonLocalReturn(lhs, target: .function(functionSymbol)),
                .nonLocalReturn(rhs, target: .function(otherFunction)),
                .returnIfEqual(lhs: lhs, rhs: rhs),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let facts = InlineCalleeFacts(function: function, sema: nil)
        #expect(facts.mergeSlotExprs == [mergeSlot])
        #expect(facts.inlineReturnCount == 3)
        #expect(facts.hasValueReturn)
        #expect(facts.hasReturnIfEqual)
        #expect(facts.bodyOwnsNonLocalReturn)
        #expect(facts.bodyLabelIDs == [7])
    }
}
#endif

#if canImport(Testing)
struct InlineCopyTargetTypeTests {
    @Test(arguments: [false, true])
    func sourceAndSerializedInlineCopiesRecoverTheReturnType(isSerialized: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let parameter = SymbolID(rawValue: 1)
        let targetSymbol = SymbolID(rawValue: 2)
        let sourceExpr: KIRExprID
        let targetExpr: KIRExprID
        if isSerialized {
            sourceExpr = KIRExprID(rawValue: 5000)
            targetExpr = KIRExprID(rawValue: 5001)
        } else {
            sourceExpr = arena.appendExpr(.symbolRef(parameter), type: types.intType)
            targetExpr = arena.appendTemporary(type: types.unitType)
        }
        let argument = arena.appendExpr(.intLiteral(23), type: types.intType)
        let target = KIRFunction(
            symbol: targetSymbol,
            name: interner.intern("inlineCopy"),
            params: [KIRParameter(symbol: parameter, type: types.intType)],
            returnType: types.intType,
            body: [
                .constValue(result: sourceExpr, value: .symbolRef(parameter)),
                .copy(from: sourceExpr, to: targetExpr),
                .call(callee: interner.intern("sink"), arguments: [targetExpr, sourceExpr], result: nil, canThrow: false),
                .returnValue(targetExpr),
            ],
            isSuspend: false, isInline: true
        )
        let module = KIRModule(files: [], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineCopyTargetType",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let pass = InlineLoweringPass()
        let initialExpressionCount = arena.expressions.count
        var labels = InlineLabelAllocator(callerBody: [])
        let expansion = try #require(pass.expandInlineCall(
            inlineTarget: target,
            arguments: [argument],
            resultType: nil,
            allFunctionsBySymbol: [:],
            module: module,
            ctx: ctx,
            callerBodyIndex: InlineCallerBodyIndex(body: []),
            calleeFacts: InlineCalleeFacts(function: target, sema: sema),
            labels: &labels
        ))
        let copy = try #require(expansion.instructions.first { instruction in
            if case .copy = instruction { return true }
            return false
        })
        guard case let .copy(from, to) = copy else {
            Issue.record("Expected a copy instruction")
            return
        }
        #expect(from == argument)
        #expect(arena.exprType(to) == types.intType)
        #expect(expansion.returnedExpr == to)
        #expect(expansion.instructions.contains(.call(callee: interner.intern("sink"), arguments: [to, from], result: nil, canThrow: false)))
        if isSerialized {
            #expect(arena.exprType(targetExpr) == nil)
            #expect(arena.expressions.count == initialExpressionCount + 1)
        } else {
            #expect(arena.exprType(targetExpr) == types.unitType)
            #expect(to != targetExpr)
            #expect(arena.expressions.count == initialExpressionCount + 1)
        }
    }
}
#endif

#if canImport(Testing)
struct InlineExpansionTargetTests {
    @Test
    func resolvesSameNamedTargetsWithoutReadingUnselectedBodies() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let local = SymbolID(rawValue: 1)
        let imported = SymbolID(rawValue: 2)
        let unavailable = SymbolID(rawValue: 3)
        let name = interner.intern("pick")
        let module = KIRModule(files: [], arena: KIRArena())
        _ = module.arena.appendDecl(.function(KIRFunction(
            symbol: local, name: name, params: [], returnType: types.unitType,
            body: [.returnUnit], isSuspend: false, isInline: true
        )))
        let store = ImportedInlineFunctionStore()
        var linkLookups: [String] = []
        store.bindParseContext(
            types: types, interner: interner, diagnostics: diagnostics,
            resolver: ImportedSymbolResolver(
                linkNameLookup: { name in
                    linkLookups.append(name)
                    return nil
                },
                fqNameLookup: { _ in nil }
            )
        )
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let contents = """
        version=2
        nameB64=\(Data("pick".utf8).base64EncodedString())
        params=0
        body:
        call calleeB64=\(Data("leaf".utf8).base64EncodedString()) linkB64=\(Data("libraryLeaf".utf8).base64EncodedString()) args=[] canThrow=false
        returnUnit
        """
        try withTemporaryFile(contents: contents, fileExtension: "kirbin") { path in
            store.register(.init(path: missingPath, signature: nil, name: name), for: local)
            store.register(.init(path: path, signature: nil, name: name), for: imported)
            store.register(.init(path: missingPath, signature: nil, name: name), for: unavailable)
            let index = InlineExpansionIndex(module: module, importedInlineFunctions: store)
            let byName = index.inlineFunctionsByName

            #expect(index.inlineTarget(callSymbol: nil, callee: name, inlineFunctionsByName: byName) == nil)
            #expect(index.inlineTarget(callSymbol: local, callee: name, inlineFunctionsByName: byName)?.body == [.returnUnit])
            #expect(store.functions.isEmpty)
            #expect(store.descriptors.count == 3)
            #expect(linkLookups.isEmpty)
            #expect(diagnostics.diagnostics.isEmpty)

            for _ in 0 ..< 2 {
                #expect(index.inlineTarget(callSymbol: imported, callee: name, inlineFunctionsByName: byName)?.symbol == imported)
            }
            #expect(linkLookups == ["libraryLeaf"])
            #expect(Set(store.functions.keys) == [imported])
            #expect(Set(store.descriptors.keys) == [local, unavailable])
            #expect(index.originalBodies[imported]?.symbol == imported)

            for _ in 0 ..< 2 {
                #expect(index.inlineTarget(callSymbol: unavailable, callee: name, inlineFunctionsByName: byName) == nil)
            }
            #expect(store.failedSymbols == [unavailable])
            #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0002"])
            #expect(Set(index.inlineFunctionsByName[name] ?? []) == [local, imported])
            #expect(store.descriptors[local] != nil)
        }
    }
}
#endif

#if canImport(Testing)
struct InlineErasedLambdaABIUnboxTraceTests {
    @Test(arguments: [false, true])
    func normalizesOnlyArgumentsWithoutAMatchingUnboxTrace(nullable: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "UnboxedInlineArgument", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let boxed = arena.appendTemporary(type: types.nullableAnyType)
        let producer = arena.appendTemporary()
        let signedAlias = KIRExprID(rawValue: .min)
        let copy = arena.appendTemporary()
        let typedErased = arena.appendTemporary(type: types.nullableAnyType)
        let overwritten = arena.appendTemporary()
        let cycle = arena.appendTemporary()
        let cyclePeer = arena.appendTemporary()
        let selfCopy = arena.appendTemporary()
        let missing = arena.appendTemporary()
        let missingCopy = arena.appendTemporary()
        let arguments = [copy, typedErased, overwritten, cycle, selfCopy, missingCopy]
        let parameterType = nullable ? types.makeNullable(types.charType) : types.charType
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("callback"),
            params: arguments.indices.map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(101 + $0)), type: parameterType)
            },
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        let unboxChar = interner.intern("kk_unbox_char")
        let staticUnboxChar = interner.intern("kk_unbox_char_static")
        let wrongUnbox = interner.intern("kk_unbox_int")
        var body: KIRLoweringEmitContext = [
            .call(callee: unboxChar, arguments: [boxed], result: producer, canThrow: false),
            .call(callee: wrongUnbox, arguments: [boxed], result: copy, canThrow: false),
            .copy(from: signedAlias, to: copy),
            .copy(from: producer, to: signedAlias),
            .copy(from: signedAlias, to: typedErased),
            .call(callee: staticUnboxChar, arguments: [boxed], result: overwritten, canThrow: false),
            .call(callee: wrongUnbox, arguments: [boxed], result: overwritten, canThrow: false),
            .call(callee: staticUnboxChar, arguments: [boxed], result: cycle, canThrow: false),
            .copy(from: cyclePeer, to: cycle),
            .copy(from: cycle, to: cyclePeer),
            .copy(from: selfCopy, to: selfCopy),
            .copy(from: missing, to: missingCopy),
            .call(callee: wrongUnbox, arguments: [boxed], result: nil, canThrow: false),
        ]
        let originalCount = body.count

        let normalized = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: arguments, lambdaFunction: lambda, module: module, ctx: ctx,
            erasedCallConvention: true, into: &body
        )

        #expect(normalized[1] == typedErased)
        try #require(body.count == originalCount + arguments.count - 1)
        #expect(body[originalCount] == .copy(from: copy, to: normalized[0]))
        #expect(arena.exprType(normalized[0]) == parameterType)
        for index in arguments.indices.dropFirst(2) {
            #expect(body[originalCount + index - 1] == .call(
                callee: unboxChar, arguments: [arguments[index]], result: normalized[index], canThrow: false
            ))
            #expect(arena.exprType(normalized[index]) == parameterType)
        }
    }

    @Test(arguments: [PrimitiveType.long, .ulong, .double])
    func sentinelCollidingNullableArgumentsKeepBoxOrSentinelForm(primitive: PrimitiveType) {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let sema = makeSemaModule(symbols: SymbolTable(), types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "UnboxedInlineArgument", interner: interner, sema: sema, diagnostics: diagnostics
        )
        let module = KIRModule(files: [], arena: arena)
        let boxed = arena.appendTemporary(type: types.nullableAnyType)
        let erased = arena.appendTemporary()
        let parameterType = types.make(.primitive(primitive, .nullable))
        let lambda = KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("callback"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 101), type: parameterType)],
            returnType: types.unitType, body: [], isSuspend: false, isInline: true
        )
        var body: KIRLoweringEmitContext = [
            .call(
                callee: ABILoweringPass.primitiveUnboxingCallee(for: primitive, interner: interner),
                arguments: [boxed], result: erased, canThrow: false
            ),
        ]

        let normalized = InlineErasedLambdaABI.unboxErasedLambdaArguments(
            arguments: [erased], lambdaFunction: lambda, module: module, ctx: ctx,
            erasedCallConvention: true, into: &body
        )

        #expect(arena.exprType(normalized[0]) == parameterType)
        #expect(body.last == .call(
            callee: ABILoweringPass.primitiveBoxingCallee(for: primitive, interner: interner),
            arguments: [erased], result: normalized[0], canThrow: false
        ))
    }
}
#endif

@Suite
struct InlineExpansionBudgetTransportBoundaryTests {
    private func function(symbol: Int32, bodyCount: Int = 0) -> KIRFunction {
        let interner = StringInterner()
        return KIRFunction(
            symbol: SymbolID(rawValue: symbol), name: interner.intern("f\(symbol)"), params: [],
            returnType: TypeSystem().unitType,
            body: Array(repeating: .nop, count: bodyCount), isSuspend: false, isInline: false
        )
    }

    @Test
    func maximumIntegerLimitsAndSignedAncestryKeepTheBudgetWireContract() {
        let arena = KIRArena()
        let budget = InlineExpansionBudget(arena: arena, limits: .init(
            work: Int.max, instructions: Int.max, expressions: Int.max, nesting: 2
        ))
        let first = function(symbol: Int32.min, bodyCount: 1)
        let second = function(symbol: -1, bodyCount: 1)
        #expect(budget.permitsOutput(Int.max, arena: arena))
        #expect(budget.permitsAdditional(Int.max, outputCount: 0, arena: arena))
        #expect(!budget.permitsAdditional(Int.max, outputCount: 1, arena: arena))

        #expect(budget.consumeWork(Int.max - 5, arena: arena))
        #expect(budget.enter(first, arena: arena, isInline: true))
        #expect(budget.enter(second, arena: arena))
        #expect(budget.work == Int.max - 2)
        #expect(budget.ancestry.map(\.rawValue) == [Int32.min, -1])
        // Rejected entry still charges the preserved ancestry length.
        #expect(!budget.enter(function(symbol: 3), arena: arena))
        #expect(budget.work == Int.max)
        budget.leave()
        budget.leave()
        #expect(budget.ancestry.isEmpty)
        #expect(budget.consumeWork(0, arena: arena))
        #expect(!budget.consumeWork(1, arena: arena))
        #expect(budget.inlineSymbols == [first.symbol])
    }
}
