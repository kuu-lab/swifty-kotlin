@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IntCountedLoopEmissionTests {
    @Test(arguments: [false, true])
    func conditionAndBackedgeKeepExactExpressionAndLabelOrder(needsContinueLabel: Bool) throws {
        let context = try semaContext(from: "fun f(): Int = 1", includeStdlib: false)
        let sema = try #require(context.sema)
        let arena = KIRArena()
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let count = arena.appendTemporary(type: sema.types.intType)
        let lt = context.interner.intern("kk_op_lt")
        let add = context.interner.intern("kk_op_add")
        let unbox = ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: context.interner)
        var instructions: [KIRInstruction] = []
        let loop = driver.callLowerer.beginIntCountedLoop(
            count: count, sema: sema, lessThanCallee: lt, needsContinueLabel: needsContinueLabel,
            arena: arena, instructions: &instructions
        )
        instructions.append(.nop) // Stand-in for caller-owned body instructions.
        if needsContinueLabel {
            instructions.append(.label(loop.continueLabel))
        }
        driver.callLowerer.finishIntCountedLoop(
            loop, addCallee: add, unboxIntCallee: unbox, arena: arena, instructions: &instructions
        )
        let index = KIRExprID(rawValue: 1)
        let one = KIRExprID(rawValue: 2)
        let falsity = KIRExprID(rawValue: 3)
        let comparison = KIRExprID(rawValue: 4)
        let added = KIRExprID(rawValue: 5)
        let unboxed = KIRExprID(rawValue: 6)
        var expected: [KIRInstruction] = [
            .constValue(result: index, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
            .constValue(result: falsity, value: .boolLiteral(false)),
            .label(10000),
            .call(callee: lt, arguments: [index, count], result: comparison, canThrow: true),
            .jumpIfEqual(lhs: comparison, rhs: falsity, target: 10001),
            .nop
        ]
        if needsContinueLabel { expected.append(.label(10002)) }
        expected += [
            .call(callee: add, arguments: [index, one], result: added, canThrow: true),
            .call(callee: unbox, arguments: [added], result: unboxed, canThrow: false),
            .copy(from: unboxed, to: index), .jump(10000), .label(10001)
        ]
        #expect(instructions == expected)
        #expect(driver.ctx.nextLoopLabel == (needsContinueLabel ? 10003 : 10002))
    }

    @Test
    func literalAndCallableArrayInitializerPathsKeepTheCountedLoop() throws {
        let context = try kirContext(from: """
        import kotlin.concurrent.atomics.AtomicIntArray
        fun array(n: Int): Array<Int> = Array(n) { i -> i + 1 }
        fun actionArray(n: Int, f: (Int) -> Int): Array<Int> = Array(n, f)
        fun intArray(n: Int): IntArray = IntArray(n) { i -> i + 1 }
        fun atomic(n: Int): AtomicIntArray = AtomicIntArray(n) { i -> i + 1 }
        fun dynamicAtomic(n: Int, f: (Int) -> Int): AtomicIntArray = AtomicIntArray(n, f)
        fun empty(): Array<Int> = Array(0) { i -> i }
        fun negative(): IntArray = IntArray(-1) { i -> i }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        for name in ["array", "actionArray", "intArray", "atomic", "dynamicAtomic", "empty", "negative"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: context.interner)
            let calls = extractCallees(from: body, interner: context.interner)
            let comparison = try #require(calls.firstIndex(of: "kk_op_lt"))
            let add = try #require(calls.lastIndex(of: "kk_op_add"))
            let unbox = try #require(calls.lastIndex(of: "kk_unbox_int"))
            #expect(comparison < add && add < unbox, "\(name): \(calls)")
        }
    }
}

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct RepeatFunctionValueLoweringTests {
    @Test
    func actionsOfUnknownOriginAreInvokedThroughTheirFunctionValue() throws {
        let source = """
        package kotlin

        fun repeat(times: Int, action: (Int) -> Unit) {}
        fun make(): (Int) -> Unit = {}
        class Holder(val action: (Int) -> Unit) {
            fun viaProperty() { repeat(3, action) }
        }
        fun viaParameter(action: (Int) -> Unit) { repeat(3, action) }
        fun viaContravariantParameter(action: (Any) -> Unit) { repeat(3, action) }
        fun viaReturnedFunction() { repeat(3, make()) }
        fun viaUnwrapped(action: ((Int) -> Unit)?) { if (action != null) repeat(3, action) }
        fun viaNotNullAssertion(action: ((Int) -> Unit)?) { repeat(3, action!!) }
        """
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], emit: .kirDump, includeStdlib: false)
            try runToKIR(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let module = try #require(context.kir)
            for name in [
                "viaProperty", "viaParameter", "viaContravariantParameter",
                "viaReturnedFunction", "viaUnwrapped", "viaNotNullAssertion",
            ] {
                let body = try findKIRFunctionBody(named: name, in: module, interner: context.interner)
                let callees = extractCallees(from: body, interner: context.interner)
                #expect(callees.filter { $0 == "kk_function_invoke" }.count == 1, "\(name): \(callees)")
            }
        }
    }
}
#endif

@Suite
struct CallSupportConstantEmissionTests {
    @Test
    func defaultAndSpreadCallsRetainTheExpectedInstructions() throws {
        let context = try kirContext(from: """
        fun defaults(a: Int = 1, b: String = "b"): String = "$a:$b"
        fun defaultCall(): String = defaults(b = "x")
        fun local(n: Int): Int {
            fun captured(x: Int = n): Int = x + n
            return captured()
        }
        inline fun <reified T> reifiedDefault(x: Int = 2): Int = x
        fun reifiedCall(): Int = reifiedDefault<String>()
        open class Base {
            open fun choose(x: Int = 3): Int = x
        }
        class Child : Base() {
            override fun choose(x: Int): Int = x + 1
            fun explicitSuper(): Int = super.choose(5)
        }
        fun virtualCall(x: Base): Int = x.choose()
        fun words(vararg x: String): Int = x.size
        fun ints(vararg x: Int): Int = x.size
        fun packed(): Int = words("a", "b")
        fun empty(): Int = words()
        fun spread(a: Array<String>): Int = words("a", *a, "z")
        fun allSpread(a: IntArray,b: IntArray): Int = ints(*a,*b)
        fun packedInts(): Int = ints(1, 2, 3)
        fun mixedInts(a: IntArray): Int = ints(1,*a,2)
        context(prefix: String)
        fun contextual(x: Int = 1): String = "$prefix:$x"
        context(prefix: String)
        fun callContext(): String = contextual()
        """, includeStdlib: false)
        let module = try #require(context.kir)
        func calls(_ name: String) throws -> [String] {
            extractCallees(
                from: try findKIRFunctionBody(named: name, in: module, interner: context.interner),
                interner: context.interner
            )
        }
        for (name, masks) in [
            ("defaults$default", 2), ("captured$default", 1),
            ("reifiedDefault$default", 1), ("choose$default", 2),
            ("contextual$default", 1)
        ] {
            #expect(try calls(name).filter { $0 == "kk_bitwise_and" }.count == masks)
        }
        for (name, stores, concat) in [
            ("packed", 2, 0), ("empty", 0, 0), ("packedInts", 3, 0),
            ("spread", 6, 1), ("allSpread", 4, 1), ("mixedInts", 6, 1)
        ] {
            let callees = try calls(name)
            #expect(callees.filter { $0 == "kk_array_new" }.count == 1)
            #expect(callees.filter { $0 == "kk_array_set" }.count == stores)
            #expect(callees.filter { $0 == "kk_vararg_spread_concat" }.count == concat)
        }
    }
}
