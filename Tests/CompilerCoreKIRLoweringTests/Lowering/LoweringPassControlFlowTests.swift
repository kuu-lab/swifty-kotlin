@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineLivenessAcrossBranchLoopAndCapturedSuspend() throws {
        let pass = CoroutineLoweringPass()
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let captured = arena.appendTemporary(type: types.intType)
        let condition = arena.appendTemporary(type: types.booleanType)
        let closure = arena.appendTemporary(type: types.anyType)
        let expressions = [captured, condition, closure] + (0..<62).map { _ in
            arena.appendTemporary(type: types.intType)
        }
        let expression63 = expressions[63]
        let expression64 = expressions[64]
        let callableSymbol = SymbolID(rawValue: 4814)
        arena.callableValueInfoByExprID[closure] = KIRCallableValueInfo(
            symbol: callableSymbol,
            callee: interner.intern("capturedSuspendBlock"),
            captureArguments: [captured],
            hasClosureParam: false
        )
        let instructions: [KIRInstruction] = [
            .constValue(result: captured, value: .intLiteral(42)),
            .constValue(result: condition, value: .boolLiteral(true)),
            .constValue(result: closure, value: .null),
            .jumpIfEqual(lhs: condition, rhs: condition, target: 20),
            .label(10),
            .call(callee: interner.intern("suspendPoint"), arguments: [], result: nil, canThrow: false),
            .call(callee: interner.intern("consume63"), arguments: [expression63], result: nil, canThrow: false),
            .call(callee: interner.intern("launch"), arguments: [closure], result: nil, canThrow: false),
            .jump(10),
            .label(20),
            .call(callee: interner.intern("consume64"), arguments: [expression64], result: nil, canThrow: false),
            .returnUnit,
        ]

        let lean = pass.computeLiveSetsByInstruction(instructions, arena: arena)
        // The branch target needs only expression64; the loop carries expression63,
        // the closure, and its capture across the suspension. The initial definitions
        // kill the corresponding incoming values. Pin both complete fixed-point
        // tables, including empty rows, rather than recomputing a second solver.
        let loopLive: Set<KIRExprID> = [captured, closure, expression63]
        let expectedIn: [Set<KIRExprID>] = [
            [expression63, expression64],
            [captured, expression63, expression64],
            [captured, condition, expression63, expression64],
            [captured, condition, closure, expression63, expression64],
            loopLive, loopLive, loopLive, loopLive, loopLive,
            [expression64], [expression64], [],
        ]
        let expectedOut: [Set<KIRExprID>] = [
            [captured, expression63, expression64],
            [captured, condition, expression63, expression64],
            [captured, condition, closure, expression63, expression64],
            [captured, closure, expression63, expression64],
            loopLive, loopLive, loopLive, loopLive, loopLive,
            [expression64], [], [],
        ]
        #expect(lean.liveIn == Dictionary(uniqueKeysWithValues: expectedIn.enumerated().map { ($0.offset, $0.element) }))
        #expect(lean.liveOut == Dictionary(uniqueKeysWithValues: expectedOut.enumerated().map { ($0.offset, $0.element) }))
        #expect(expression63.rawValue == 63)
        #expect(expression64.rawValue == 64)

        let spillPlan = pass.buildSpillPlan(
            transitionSourceIndexes: [5],
            liveOutByInstruction: lean.liveOut,
            transitionsByResumeLabel: [:]
        )
        #expect(spillPlan.exprsByTransitionSource[5]?.contains(captured) == true)

    }

}

extension LoweringPassRegressionTests {
    @Test
    func testElvisLowersToShortCircuitBranchInsteadOfStrictRuntimeCall() throws {
        let source = """
        fun firstOr(x: Int?): Int {
            val v = x ?: -1
            return v
        }
        fun main() {
            println(firstOr(5))
        }
        """
        let ctx = try kirContext(from: source, moduleName: "ElvisShortCircuit", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "firstOr", in: module, interner: ctx.interner)

        #expect(body.contains(where: { if case .jumpIfNotNull = $0 { true } else { false } }),
                "?: must guard its fallback with a non-null branch; body: \(body)")
    }

    @Test
    func testElvisDoesNotEmitFallbackCallBeforeNullCheck() throws {
        let source = """
        fun fallback(): Int = 0
        fun firstOr(x: Int?): Int {
            val v = x ?: fallback()
            return v
        }
        fun main() {
            println(firstOr(5))
        }
        """
        let ctx = try kirContext(from: source, moduleName: "ElvisFallbackOrder", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "firstOr", in: module, interner: ctx.interner)

        let branchIndex = try #require(
            body.firstIndex(where: { if case .jumpIfNotNull = $0 { true } else { false } }),
            "?: must guard its fallback with a non-null branch; body: \(body)"
        )
        let fallbackIndex = try #require(
            body.firstIndex(where: {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee).contains("fallback")
            }),
            "the fallback call must be emitted; body: \(body)"
        )
        #expect(fallbackIndex > branchIndex,
                "the fallback must be evaluated only on the null path; body: \(body)")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testPairDestructuringAfterPartitionEmitsComponentNCalls() throws {
        let source = """
        fun main(): Int {
            val (evens, odds) = listOf(1, 2, 3, 4).partition { it % 2 == 0 }
            return evens.size + odds.size
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "PairDestructuringPartition",
                emit: .kirDump,
                includeStdlib: true
            )
            try runToLowering(ctx)

            #expect(
                !ctx.diagnostics.diagnostics.contains(where: { $0.severity == .error }),
                "Expected no errors, got: \(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" })"
            )

            let module = try #require(ctx.kir, "KIR module must be present after lowering")

            var allCallees: [String] = []
            for function in findAllKIRFunctions(in: module) {
                allCallees.append(contentsOf: extractCallees(from: function.body, interner: ctx.interner))
            }

            #expect(
                allCallees.contains("component1"),
                "Expected component1() call for the first component; callees: \(allCallees)"
            )
            #expect(
                allCallees.contains("component2"),
                "Expected component2() call for the second component; callees: \(allCallees)"
            )
        }
    }

}

extension LoweringPassRegressionTests {
    @Test
    func testMemberFieldCompoundAssignCallsOverriddenToString() throws {
        let source = """
        class Foo(val x: Int) {
            override fun toString(): String = "Foo(" + x + ")"
        }
        class Holder(var s: String)
        fun appendFoo(h: Holder, f: Foo) {
            h.s += f
        }
        fun main() {
            val h = Holder("v=")
            appendFoo(h, Foo(1))
            println(h.s)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "MemberCompoundAssignClass", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "appendFoo", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "the RHS class value must call its own toString() override; callees: \(callees)")
    }
}

extension LoweringPassRegressionTests {
    @Test(arguments: [0, 1, 2], [false, true])
    func coroutineBuilderSelectsOnlyOneDistinctInnerProducer(mode: Int, iterator: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        func symbol(_ name: String) -> SymbolID {
            defineSemanticSymbol(in: fixture, kind: .function, fqName: [name])
        }
        let caller = symbol("caller"), adapter = symbol("adapter")
        let first = symbol("firstProducer"), second = symbol("secondProducer")
        func parameter(_ name: String) -> KIRParameter {
            KIRParameter(symbol: defineSemanticSymbol(in: fixture, kind: .valueParameter,
                                                      fqName: [name, "scope"]), type: type)
        }
        let adapterParam = parameter("adapter")
        let scope = arena.appendExpr(.symbolRef(adapterParam.symbol), type: type)
        let targets = mode == 0 ? [] : mode == 1 ? [first, first] : [first, first, second]
        let body = targets.map { target in
            KIRInstruction.call(symbol: target,
                                callee: fixture.interner.intern(target == first ? "firstProducer" : "secondProducer"),
                                arguments: [scope], result: nil, canThrow: false)
        } + [.returnUnit]
        let adapterFn = KIRFunction(symbol: adapter, name: fixture.interner.intern("adapter"),
                                    params: [adapterParam], returnType: fixture.types.unitType,
                                    body: body, isSuspend: true, isInline: false)
        let block = arena.appendExpr(.symbolRef(adapter))
        let environment = arena.appendExpr(.intLiteral(19), type: type)
        let result = arena.appendTemporary(type: fixture.types.nullableAnyType)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let builder = iterator ? "iterator_builder_build" : "sequence_builder_build"
        let callerFn = KIRFunction(
            symbol: caller, name: fixture.interner.intern("caller"), params: [], returnType: fixture.types.nullableAnyType,
            body: [.call(callee: runtime(builder), arguments: [block, environment], result: result, canThrow: false),
                   .returnValue(result)], isSuspend: false, isInline: false
        )
        let producerFns = [(first, "firstProducer"), (second, "secondProducer")].map { producer, name in
            KIRFunction(symbol: producer, name: fixture.interner.intern(name), params: [parameter(name)],
                        returnType: fixture.types.unitType, body: [.returnUnit], isSuspend: true, isInline: false)
        }
        let ids = ([callerFn, adapterFn] + producerFns).map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: ids)], arena: arena)
        let ctx = makeKIRContext(moduleName: "BuilderDistinctProducer", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let rewritten = try #require(arena.function(for: caller))
        let launch = try #require(kirCalls(in: rewritten.body).first { $0.callee == runtime(builder + "_coro") })
        try #require(launch.arguments.count == 3)
        #expect(launch.arguments[2] == environment && launch.result == result && !launch.canThrow)
        let expectedProducer = !iterator && mode == 1 ? first : adapter
        let wrapper = try #require(arena.function(for: expectedProducer))
        let factory = try #require(kirCalls(in: wrapper.body).first { $0.callee == runtime("coroutine_continuation_new") })
        let functionID = try #require(factory.arguments.first)
        #expect(arena.expr(launch.arguments[1]) == arena.expr(functionID))
        guard case let .symbolRef(entry)? = arena.expr(launch.arguments[0]) else {
            Issue.record("expected builder entry point")
            return
        }
        let entryFn = try #require(arena.function(for: entry))
        #expect(entryFn.params.count == 1)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testStringEncodingRangeDefaultKeepsSelectedOverload() throws {
        let source = """
        fun byIndex(text: String): ByteArray = text.encodeToByteArray(1)
        fun byCharset(text: String, charset: Charset): ByteArray = text.encodeToByteArray(charset)
        """
        let ctx = try loweringContext(from: source, emit: .kirDump, includeStdlib: true)
        let module = try #require(ctx.kir)
        let indexed = try findKIRFunction(named: "byIndex", in: module, interner: ctx.interner)
        let charset = try findKIRFunction(named: "byCharset", in: module, interner: ctx.interner)
        let indexCallees = extractCallees(from: indexed.body, interner: ctx.interner)
        let charsetCallees = extractCallees(from: charset.body, interner: ctx.interner)
        #expect(indexCallees.contains { $0.contains("encodeToByteArray") && $0.contains("$default") })
        #expect(charsetCallees == ["encodeToByteArray"], "Callees: \(charsetCallees)")
    }
}
