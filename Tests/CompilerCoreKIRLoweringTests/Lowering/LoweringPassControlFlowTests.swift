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
        #expect(pass.computeLiveOutByInstruction(instructions, arena: arena) == lean.liveOut)
        let zeroWidth: [KIRInstruction] = [.nop, .returnUnit]
        let zeroWidthFull = pass.computeLiveSetsByInstruction(zeroWidth, arena: arena)
        #expect(zeroWidthFull.liveIn == [0: [], 1: []])
        #expect(zeroWidthFull.liveOut == [0: [], 1: []])
        #expect(pass.computeLiveOutByInstruction(zeroWidth, arena: arena) == zeroWidthFull.liveOut)
        #expect(pass.computeLiveOutByInstruction([], arena: arena).isEmpty)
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

        let empty = pass.computeLiveSetsByInstruction([], arena: arena)
        #expect(empty.liveIn.isEmpty && empty.liveOut.isEmpty)
        let invalid = KIRExprID.invalid
        let negative = KIRExprID(rawValue: -2)
        let distant = KIRExprID(rawValue: Int32.max)
        let defsOnly = KIRExprID(rawValue: Int32.min)
        let duplicates: [KIRInstruction] = [
            .constValue(result: defsOnly, value: .intLiteral(0)),
            .call(callee: interner.intern("probe"), arguments: [invalid, invalid, closure, closure],
                  result: distant, canThrow: true, thrownResult: negative),
            .virtualCall(callee: interner.intern("probe"), receiver: distant, arguments: [distant, invalid],
                         result: nil, canThrow: false, dispatch: .vtable(slot: 0)),
            .copy(from: distant, to: captured),
            .returnValue(negative),
        ]
        let edgeCase = pass.computeLiveSetsByInstruction(duplicates, arena: arena)
        let initial: Set<KIRExprID> = [invalid, closure, captured]
        let beforeVirtual: Set<KIRExprID> = [distant, invalid, negative]
        let beforeCopy: Set<KIRExprID> = [distant, negative]
        #expect(edgeCase.liveIn == [0: initial, 1: initial, 2: beforeVirtual, 3: beforeCopy, 4: [negative]])
        #expect(edgeCase.liveOut == [0: initial, 1: beforeVirtual, 2: beforeCopy, 3: [negative], 4: []])
    }

}

extension LoweringPassRegressionTests {
    @Test(arguments: [0, 1, 63, 64, 65, 129], [false, true])
    func testCoroutineLivenessDecodesSparseAndDenseWordsInAscendingOrder(variableCount: Int, dense: Bool) throws {
        let selected = dense ? Array(0..<variableCount) : [0, 63, 64, 128].filter { $0 < variableCount }
        let killed = Array(selected.suffix(1))
        let remaining = Array(selected.dropLast())
        let rows = try #require(LeanCoroutineLivenessPlanner.solve(
            successors: [[1], [2], []],
            uses: [[], [], Array(selected.reversed()) + killed],
            defs: [[], killed, []],
            variableCount: variableCount
        ))
        #expect(rows.liveIn == [remaining, remaining, selected])
        #expect(rows.liveOut == [remaining, selected, []])
    }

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

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineSpillRowsExcludeOwnResultButKeepEarlierResults() {
        let first = KIRExprID(rawValue: 9)
        let second = KIRExprID(rawValue: 2)
        let shared = KIRExprID(rawValue: 7)
        let ignored = KIRExprID(rawValue: 1)
        let plan = CoroutineLoweringPass().buildSpillPlan(
            transitionSourceIndexes: [5, 9, 12, 15],
            liveOutByInstruction: [
                5: [first, shared, second], 9: [first, second],
                15: [shared], 77: [ignored],
            ],
            transitionsByResumeLabel: [
                1: .init(sourceInstructionIndex: 5, callResultExpr: first, suspendingInstructionCallInfo: nil),
                2: .init(sourceInstructionIndex: 9, callResultExpr: second, suspendingInstructionCallInfo: nil),
                3: .init(sourceInstructionIndex: 12, callResultExpr: nil, suspendingInstructionCallInfo: nil),
                4: .init(sourceInstructionIndex: 15, callResultExpr: ignored, suspendingInstructionCallInfo: nil),
            ]
        )
        #expect(plan.exprsByTransitionSource == [5: [second, shared], 9: [first], 12: [], 15: [shared]])
        #expect(plan.slotByExpr == [second: 0, shared: 1, first: 2])
        let empty = CoroutineLoweringPass().buildSpillPlan(
            transitionSourceIndexes: [], liveOutByInstruction: [77: [ignored]], transitionsByResumeLabel: [:]
        )
        #expect(empty.exprsByTransitionSource.isEmpty)
        #expect(empty.slotByExpr.isEmpty)
    }
}
