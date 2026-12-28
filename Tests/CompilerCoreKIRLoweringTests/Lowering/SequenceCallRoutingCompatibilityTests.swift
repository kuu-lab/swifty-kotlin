import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceSortedSetCompatibilityTests {
    enum Binding: CaseIterable {
        case none, direct, recovered
    }

    @Test(arguments: [false, true], Binding.allCases)
    func sortedSetFallbackIsReceiverOnlyAndNonthrowing(markedIterable: Bool, binding: Binding) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let name = interner.intern("toSortedSet")
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiverType = markedIterable ? fixture.types.anyType : sequenceType
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        if markedIterable {
            fixture.bindings.markCollectionExpr(receiver)
        }
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        if binding != .none {
            let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", "toSortedSet"])
            fixture.symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiverType, parameterTypes: [], returnType: fixture.types.anyType
            ), for: tentative)
            if binding == .recovered {
                fixture.bindings.bindCallableTarget(expr, target: .symbol(tentative))
            } else {
                fixture.bindings.bindCall(
                    expr, binding: CallBinding(chosenCallee: tentative, substitutedTypeArguments: [], parameterMapping: [:])
                )
            }
        }
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            expr, receiverExpr: receiver, calleeName: name, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        try #require(instructions.count == 1)
        guard case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = instructions[0] else {
            Issue.record("Expected the receiver-only nonthrowing sorted-set bridge")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(callee) == "kk_sequence_toSortedSet")
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        #expect(!canThrow)
        #expect(thrownResult == nil)
    }
}

@Suite
struct SequenceBinaryCompatibilityTests {
    @Test(arguments: [false, true], [false, true])
    func bareSequenceOperatorPreservesExistingCollectionAndElementRoutes(minus: Bool, collection: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let lhs = appendTypedExpr(.intLiteral(11, range), type: sequenceType, fixture: fixture)
        let rhs = appendTypedExpr(.intLiteral(37, range), type: collection ? sequenceType : fixture.types.intType, fixture: fixture)
        if collection { fixture.bindings.markCollectionExpr(rhs) }
        let op: BinaryOp = minus ? .subtract : .add
        let expr = appendTypedExpr(.binary(op: op, lhs: lhs, rhs: rhs, range: range), type: sequenceType, fixture: fixture)
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerBinaryExpr(
            expr, op: op, lhs: lhs, rhs: rhs, ast: fixture.ast, sema: fixture.sema,
            arena: fixture.kirArena, interner: fixture.interner,
            propertyConstantInitializers: [:], instructions: &instructions
        )
        func operand(_ literal: Int64) throws -> KIRExprID {
            try #require(instructions.compactMap { instruction -> KIRExprID? in
                guard case let .constValue(id, .intLiteral(value)) = instruction,
                      value == literal else { return nil }
                return id
            }.first)
        }
        let left = try operand(11)
        let right = try operand(37)
        let calls = kirCalls(in: instructions)
        if minus && collection {
            #expect(calls.isEmpty)
            #expect(instructions.last == .copy(from: left, to: result))
        } else {
            try #require(calls.count == (!minus && !collection ? 2 : 1))
            let call = try #require(calls.last)
            #expect(fixture.interner.resolve(call.callee) == (minus ? "kk_sequence_minus" : "kk_sequence_plus"))
            #expect(call.result == result)
            #expect(!call.canThrow && call.thrownResult == nil)
            if !minus && !collection {
                let wrap = try #require(calls.first)
                #expect(fixture.interner.resolve(wrap.callee) == "kk_sequence_of_single")
                #expect(wrap.arguments == [right])
                let wrapped = try #require(wrap.result)
                #expect(call.arguments == [left, wrapped])
            } else {
                #expect(call.arguments == [left, right])
            }
        }
    }

    @Test(arguments: [false, true], [false, true])
    func trackedSequencePipelinePreservesExistingCollectionAndElementRoutes(minus: Bool, collection: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(interner: interner)
        let lookup = CollectionLiteralLookupTables(interner: interner)
        let pass = CollectionLiteralConstructionLoweringPass(sourceBackedPreservation: SourceBackedCallPreservationPolicy())
        let receiver = arena.appendTemporary(type: nil)
        let argument = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let callee = minus ? lookup.minusMemberName : lookup.plusMemberName
        let original = KIRInstruction.call(callee: callee, arguments: [receiver, argument], result: result, canThrow: true)
        var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
        state.sequenceExprIDs.insert(receiver.rawValue)
        if collection { state.listExprIDs.insert(argument.rawValue) }
        var emitted = KIRLoweringEmitContext()
        #expect(pass.rewriteSequencePipelineCall(
            symbol: nil, callee: callee, arguments: [receiver, argument], result: result,
            instruction: original, module: module, ctx: context, lookup: lookup,
            state: &state, loweredBody: &emitted
        ))
        if minus && collection {
            #expect(emitted.instructions == [original])
            #expect(!state.sequenceExprIDs.contains(result.rawValue))
        } else {
            let calls = kirCalls(in: emitted.instructions)
            try #require(calls.count == (!minus && !collection ? 2 : 1))
            let call = try #require(calls.last)
            #expect(call.callee == (minus ? lookup.kkSequenceMinusName : lookup.kkSequencePlusName))
            #expect(call.result == result)
            #expect(!call.canThrow && call.thrownResult == nil)
            #expect(state.sequenceExprIDs.contains(result.rawValue))
            if !minus && !collection {
                let wrap = try #require(calls.first)
                #expect(wrap.callee == lookup.kkSequenceOfSingleName)
                #expect(wrap.arguments == [argument])
                let wrapped = try #require(wrap.result)
                #expect(call.arguments == [receiver, wrapped])
            } else {
                #expect(call.arguments == [receiver, argument])
            }
        }
    }
}


#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import TestStdlibCache

@Suite
struct SequenceFlatMapLoweringRoutingTests {
    @Test
    func scalarFlatMapPlanPreservesEveryCallbackAndReceiverCombination() throws {
        typealias Planner = LeanSequenceFlatMapPlanner
        let operations: [Planner.Operation] = [.flatMap, .flatMapIndexed]
        let callbacks: [Planner.CallbackForm] = [.packedFunctionValue, .expandedCalleeEnvironment]
        for operation in operations {
            for callback in callbacks {
                for flags in 0 ..< 8 {
                    let sequence = flags & 1 != 0
                    let array = flags & 2 != 0
                    let stdlib = flags & 4 != 0
                    let plan = try #require(Planner.plan(
                        operation: operation, callbackForm: callback,
                        receiverIsSequence: sequence, receiverIsArray: array, isSequenceStdlibFunction: stdlib
                    ))
                    let rewrite = sequence && !array && stdlib
                    let action: Planner.Action = !rewrite ? .preserve
                        : (callback == .packedFunctionValue ? .unpackPackedFunctionValue : .useExpandedCalleeEnvironment)
                    #expect(plan.action == action)
                    #expect(plan.resultIsSequence == rewrite)
                }
            }
        }
    }

    private func lowerSource(_ source: String, moduleName: String) throws -> (CompilationContext, KIRModule) {
        TestStdlibCache.shared.prepare()
        let stdlibLibraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        var result: (CompilationContext, KIRModule)?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: moduleName,
                emit: .kirDump,
                includeStdlib: true,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: true
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            result = (ctx, try runCollectionLiteralPassOnly(ctx))
        }
        return try #require(result)
    }

    private func call(
        named name: String,
        in body: [KIRInstruction],
        interner: StringInterner
    ) throws -> LoweringTestCall {
        let matches = loweringCalls(in: body).filter { interner.resolve($0.callee) == name }
        try #require(matches.count == 1, "Expected one \(name) call, got: \(matches)")
        return try #require(matches.first)
    }

    @Test(arguments: [false, true], [false, true])
    func admittedFlatMapUsesExistingCallbackABI(indexed: Bool, hasResult: Bool) throws {
        for expanded in [false, true] {
            for tracked in [false, true] {
                let interner = StringInterner()
                let arena = KIRArena()
                let module = KIRModule(files: [], arena: arena)
                let context = makeKIRContext(interner: interner)
                let lookup = CollectionLiteralLookupTables(interner: interner)
                let pass = CollectionLiteralConstructionLoweringPass(
                    sourceBackedPreservation: SourceBackedCallPreservationPolicy()
                )
                let receiver = arena.appendTemporary(type: nil)
                let callback = arena.appendTemporary(type: nil)
                let environment = arena.appendTemporary(type: nil)
                let result = hasResult ? arena.appendTemporary(type: nil) : nil
                let arguments = expanded ? [receiver, callback, environment] : [receiver, callback]
                let callee = indexed ? lookup.flatMapIndexedName : lookup.flatMapName
                let original = KIRInstruction.call(
                    callee: callee, arguments: arguments, result: result, canThrow: false
                )
                var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                if tracked { state.sequenceExprIDs.insert(receiver.rawValue) }
                var emitted = KIRLoweringEmitContext()
                let handled = pass.rewriteSequencePipelineCall(
                    symbol: nil, callee: callee, arguments: arguments, result: result,
                    instruction: original, module: module, ctx: context, lookup: lookup,
                    state: &state, loweredBody: &emitted
                )
                #expect(handled == tracked)
                if !tracked {
                    #expect(emitted.isEmpty)
                    #expect(state.sequenceExprIDs.isEmpty)
                    continue
                }

                let calls = kirCalls(in: emitted.instructions)
                try #require(calls.count == (expanded ? 1 : 3))
                let bridge = try #require(calls.last)
                #expect(bridge.callee == (indexed ? lookup.kkSequenceFlatMapIndexedName : lookup.kkSequenceFlatMapName))
                #expect(bridge.result == result)
                #expect(!bridge.canThrow)
                #expect(bridge.thrownResult == nil)
                if expanded {
                    #expect(bridge.arguments == arguments)
                } else {
                    let fnPtr = try #require(calls[0].result)
                    let closure = try #require(calls[1].result)
                    #expect(calls[0].callee == interner.intern(LoweringPassRegressionTests.RuntimeCall.functionValueFnPtr.name))
                    #expect(calls[1].callee == interner.intern(LoweringPassRegressionTests.RuntimeCall.functionValueClosureRaw.name))
                    #expect(calls[0].arguments == [callback])
                    #expect(calls[1].arguments == [callback])
                    #expect(bridge.arguments == [receiver, fnPtr, closure])
                }
                var expected: Set<Int32> = [receiver.rawValue]
                if let result { expected.insert(result.rawValue) }
                #expect(state.sequenceExprIDs == expected)
            }
        }
    }

    @Test(arguments: [false, true], [false, true])
    func sequenceLimitPreservesOriginalCallThrowChannel(isTake: Bool, hasThrown: Bool) throws {
        for originalIsCall in [false, true] {
            let interner = StringInterner()
            let arena = KIRArena()
            let module = KIRModule(files: [], arena: arena)
            let context = makeKIRContext(interner: interner)
            let lookup = CollectionLiteralLookupTables(interner: interner)
            let pass = CollectionLiteralConstructionLoweringPass(
                sourceBackedPreservation: SourceBackedCallPreservationPolicy()
            )
            let receiver = arena.appendTemporary(type: nil)
            let count = arena.appendTemporary(type: nil)
            let result = arena.appendTemporary(type: nil)
            let thrown = hasThrown ? arena.appendTemporary(type: nil) : nil
            let callee = isTake ? lookup.takeName : lookup.dropName
            let instruction: KIRInstruction = originalIsCall
                ? .call(callee: callee, arguments: [receiver, count], result: result, canThrow: true, thrownResult: thrown)
                : .nop
            var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
            state.sequenceExprIDs.insert(receiver.rawValue)
            var emitted = KIRLoweringEmitContext()
            #expect(pass.rewriteSequencePipelineCall(
                symbol: nil, callee: callee, arguments: [receiver, count], result: result,
                instruction: instruction, module: module, ctx: context, lookup: lookup,
                state: &state, loweredBody: &emitted
            ))
            #expect(emitted.instructions == [.call(
                callee: isTake ? lookup.kkSequenceTakeName : lookup.kkSequenceDropName,
                arguments: [receiver, count], result: result, canThrow: true,
                thrownResult: originalIsCall ? thrown : nil
            )])
            #expect(state.sequenceExprIDs == [receiver.rawValue, result.rawValue])
        }
    }

    @Test
    func sourceBackedFlatMapShadowKeepsItsCall() throws {
        let (ctx, module) = try lowerSource(
            """
            fun flatMap(sequence: Sequence<Int>, transform: (Int) -> Iterable<Int>): Sequence<Int> = sequence

            fun main() {
                val result = flatMap(sequenceOf(1), { listOf(it) })
                println(result)
            }
            """,
            moduleName: "SequenceFlatMapSourceShadow"
        )
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let shadow = try call(named: "flatMap", in: body, interner: ctx.interner)
        let symbol = try #require(shadow.symbol)
        #expect(sema.symbols.isSourceBackedSymbol(symbol))
        #expect(!loweringCalls(in: body).contains { ctx.interner.resolve($0.callee) == "kk_sequence_flatMap" })
    }

}
#endif
