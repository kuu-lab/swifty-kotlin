@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineLivenessMatchesSwiftReferenceAcrossBranchLoopAndCapturedSuspend() throws {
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
        let reference = swiftReferenceLiveness(instructions, arena: arena, pass: pass)

        #expect(lean.liveIn == reference.liveIn)
        #expect(lean.liveOut == reference.liveOut)
        #expect(expression63.rawValue == 63)
        #expect(expression64.rawValue == 64)
        #expect(lean.liveOut[3]?.contains(expression63) == true)
        #expect(lean.liveOut[3]?.contains(expression64) == true)
        #expect(lean.liveOut[5]?.contains(expression63) == true)
        #expect(lean.liveOut[5]?.contains(expression64) == false)
        #expect(lean.liveIn[10]?.contains(expression63) == false)
        #expect(lean.liveIn[10]?.contains(expression64) == true)
        #expect(lean.liveOut[5]?.contains(captured) == true)

        let spillPlan = pass.buildSpillPlan(
            transitionSourceIndexes: [5],
            liveOutByInstruction: lean.liveOut,
            transitionsByResumeLabel: [:]
        )
        #expect(spillPlan.exprsByTransitionSource[5]?.contains(captured) == true)

    }

    private func swiftReferenceLiveness(
        _ instructions: [KIRInstruction],
        arena: KIRArena,
        pass: CoroutineLoweringPass
    ) -> (liveIn: [Int: Set<KIRExprID>], liveOut: [Int: Set<KIRExprID>]) {
        var labelToInstructionIndex: [Int32: Int] = [:]
        for (index, instruction) in instructions.enumerated() {
            if case let .label(labelID) = instruction {
                labelToInstructionIndex[labelID] = index
            }
        }

        var successors = Array(repeating: [Int](), count: instructions.count)
        var uses = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        var defs = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        for (index, instruction) in instructions.enumerated() {
            successors[index] = pass.instructionSuccessors(
                at: index,
                instruction: instruction,
                totalInstructions: instructions.count,
                labelToInstructionIndex: labelToInstructionIndex
            )
            uses[index] = pass.usedExprIDs(in: instruction)
            switch instruction {
            case let .call(_, _, arguments, _, _, _, _, _):
                for argument in arguments {
                    uses[index].formUnion(arena.callableValueInfo(for: argument)?.captureArguments ?? [])
                }
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                for argument in [receiver] + arguments {
                    uses[index].formUnion(arena.callableValueInfo(for: argument)?.captureArguments ?? [])
                }
            default:
                break
            }
            defs[index] = pass.definedExprIDs(in: instruction)
        }

        var liveIn = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        var liveOut = liveIn
        var changed = true
        while changed {
            changed = false
            for index in instructions.indices.reversed() {
                let newLiveOut = successors[index].reduce(into: Set<KIRExprID>()) { result, successor in
                    result.formUnion(liveIn[successor])
                }
                let newLiveIn = uses[index].union(newLiveOut.subtracting(defs[index]))
                if newLiveIn != liveIn[index] || newLiveOut != liveOut[index] {
                    liveIn[index] = newLiveIn
                    liveOut[index] = newLiveOut
                    changed = true
                }
            }
        }
        return (
            Dictionary(uniqueKeysWithValues: liveIn.enumerated().map { ($0.offset, $0.element) }),
            Dictionary(uniqueKeysWithValues: liveOut.enumerated().map { ($0.offset, $0.element) })
        )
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

        #expect(!extractCallees(from: body, interner: ctx.interner).contains(RuntimeCall.opElvis.name),
                "?: must not evaluate both operands through the strict runtime helper")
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

            #expect(
                allCallees.contains(RuntimeCall.listSize.name),
                "Expected __kk_list_size for evens.size / odds.size; callees: \(allCallees)"
            )
        }
    }

}

extension LoweringPassRegressionTests {
    private func loweredCallees(for source: String, function functionName: String, includeStdlib: Bool = true) throws -> [String] {
        var callees: [String] = []
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .object, includeStdlib: includeStdlib)
            try runToLowering(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Unexpected errors for \(path): \(errors.map(\.message))")
            }

            let module: KIRModule = try #require(ctx.kir)
            let interner = ctx.interner
            let function = try findKIRFunction(named: functionName, in: module, interner: interner)
            callees = extractCallees(from: function.body, interner: interner)
        }
        return callees
    }

    @Test(arguments: ["a === d", "d === a", "a !== d", "d !== a"])
    func testIdentityEqualityAgainstAnyBoxesDoubleOperand(comparison: String) throws {
        let source = """
        fun compare(a: Any, d: Double): Boolean = \(comparison)
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        let equalityCallee = comparison.contains("!") ? RuntimeCall.opNe.name : RuntimeCall.opEq.name
        #expect(callees.contains(RuntimeCall.boxDoubleNonnullStatic.name), "The raw Double operand must be boxed for the identity check: \(callees)")
        #expect(callees.contains(equalityCallee), "Boxed operands compare handles via \(equalityCallee): \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_unbox_") }.isEmpty, "The Any operand must not be unboxed to raw bits: \(callees)")
    }

    @Test(arguments: ["a === i", "i === a"])
    func testIdentityEqualityAgainstAnyBoxesIntOperand(comparison: String) throws {
        let source = """
        fun compare(a: Any, i: Int): Boolean = \(comparison)
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.boxIntStatic.name), "The raw Int operand must be boxed for the identity check: \(callees)")
        #expect(callees.contains(RuntimeCall.opEq.name), "Boxed operands compare handles via kk_op_eq: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_unbox_") }.isEmpty, "The Any operand must not be unboxed to raw bits: \(callees)")
    }

    @Test
    func testIdentityEqualityAgainstNullableAnyBoxesPrimitiveOperand() throws {
        let source = """
        fun compare(a: Any?, d: Double): Boolean = a === d
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        // The nonnull box callee is required here: kk_box_double_static would
        // pass the -0.0 bit pattern (== the null sentinel) through as "null",
        // making `null === -0.0` true.
        #expect(callees.contains(RuntimeCall.boxDoubleNonnullStatic.name), "A non-null Double must box unconditionally: \(callees)")
        #expect(callees.contains(RuntimeCall.opEq.name), "Boxed operands compare handles via kk_op_eq: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_unbox_") }.isEmpty, "The Any? operand must not be unboxed to raw bits: \(callees)")
    }

    @Test
    func testIdentityEqualityBetweenReferencesBoxesNothing() throws {
        let source = """
        fun compare(a: Any, b: Any): Boolean = a === b
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.opEq.name), "Reference identity still compares handles: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_box_") }.isEmpty, "Reference operands keep their handles: \(callees)")
    }

    @Test
    func testIdentityEqualityBetweenNonNullIntsKeepsValueCompare() throws {
        // JVM's deprecated `Int === Int` is `==`: `f(1000, 1000)` is true even
        // though the boxes would differ. Boxing here would flip it to false.
        let source = """
        fun compare(a: Int, b: Int): Boolean = a === b
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.opEq.name), "Int === Int keeps JVM value equality: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_box_") }.isEmpty, "Non-null primitive operands must not box: \(callees)")
    }

    @Test
    func testIdentityEqualityBetweenNonNullDoublesKeepsIEEECompare() throws {
        let source = """
        fun compare(a: Double, b: Double): Boolean = a === b
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains("kk_op_deq"), "Double === Double keeps the IEEE path: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_box_") }.isEmpty, "Non-null primitive operands must not box: \(callees)")
    }

    @Test
    func testIdentityEqualityBetweenNullableAndNonNullIntStillBoxesBoth() throws {
        let source = """
        fun compare(a: Int?, b: Int): Boolean = a === b
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.boxIntStatic.name), "Both operands must box for the identity check: \(callees)")
        #expect(callees.contains(RuntimeCall.opEq.name), "Boxed operands compare handles via kk_op_eq: \(callees)")
    }

    @Test
    func testIdentityEqualityAgainstTypeParameterBoxesPrimitiveOperand() throws {
        let source = """
        fun <T> compare(t: T, d: Double): Boolean = t === d
        """
        let callees = try loweredCallees(for: source, function: "compare", includeStdlib: false)
        #expect(callees.contains(RuntimeCall.boxDoubleNonnullStatic.name), "The raw Double operand must be boxed for the identity check: \(callees)")
        #expect(callees.contains(RuntimeCall.opEq.name), "Boxed operands compare handles via kk_op_eq: \(callees)")
        #expect(callees.filter { $0.hasPrefix("kk_unbox_") }.isEmpty, "The type-parameter operand must not be unboxed to raw bits: \(callees)")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testMemberFieldCompoundAssignConvertsNonStringRHSBeforeConcat() throws {
        let source = """
        class Holder(var s: String)
        fun appendInt(h: Holder, x: Int) {
            h.s += x
        }
        fun main() {
            val h = Holder("n=")
            appendInt(h, 42)
            println(h.s)
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "MemberCompoundAssignInt", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "appendInt", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains(RuntimeCall.anyToString.name),
                "a non-String RHS must be converted before __kk_string_concat_flat; callees: \(callees)")
    }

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
        #expect(!indexCallees.contains("__kk_string_encodeToByteArray_charset_flat"))
        #expect(charsetCallees == ["encodeToByteArray"], "Callees: \(charsetCallees)")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testCharSequenceIfEmptyUsesLengthOnlyRuntimeFallback() throws {
        let source = """
        fun choose(value: CharSequence): CharSequence = value.ifEmpty { "fallback" }
        """

        let ctx = try loweringContext(from: source, moduleName: "CharSequenceIfEmptyRuntimeFallback", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "choose", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(
            callees.contains("kk_charsequence_ifEmpty"),
            "CharSequence.ifEmpty should use the runtime fallback; callees: \(callees)"
        )
    }
}
