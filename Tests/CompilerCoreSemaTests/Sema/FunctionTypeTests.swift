@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct FunctionNNominalResolutionTests {
    @Test
    func functionNTypesCanBeNamedAndImplemented() throws {
        let source = """
        val simple: Function1<Int, Int> = { it + 1 }
        val qualified: kotlin.Function1<Int, Int> = simple

        class Increment : Function1<Int, Int> {
            override fun invoke(value: Int): Int = value + 1
        }

        class Constant : Function0<Int> {
            override fun invoke(): Int = 42
            fun callSelf(): Int = this()
        }

        fun main() {
            println(simple(1))
            println(qualified(2))
            println(Increment()(3))
            println(Constant().callSelf())
        }
        """

        let context = try semaContext(from: source)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, Comment(rawValue: "Unexpected diagnostics: \(errors)"))
    }

    /// KUU-3875: a local class implementing a FunctionN interface — or merely
    /// declaring an `operator invoke` member — still constructs via `C()`:
    /// the class name is a classifier, not a callable value, so the invoke
    /// convention must not intercept the constructor call. Function-type
    /// supertypes (`() -> Int`, `suspend () -> Int`) record the same
    /// FunctionN / SuspendFunctionN edge the nominal spelling does.
    @Test
    func localClassWithFunctionSupertypeStillConstructs() throws {
        let source = """
        fun checkSuspend(block: suspend () -> Int) {}

        fun main() {
            class Nominal : Function0<Int> {
                override fun invoke(): Int = 42
            }
            println(Nominal().invoke())
            println(Nominal()())

            class Unary : Function1<Int, String> {
                override fun invoke(value: Int): String = "v" + value
            }
            println(Unary().invoke(5))

            class FnType : () -> Int {
                override fun invoke(): Int = 7
            }
            println(FnType().invoke())

            class SuspendFn : suspend () -> Int {
                override suspend fun invoke(): Int = 1
            }
            val suspendInstance = SuspendFn()
            checkSuspend(suspendInstance)

            class Generic<T> : Function1<T, String> {
                override fun invoke(value: T): String = "g" + value
            }
            println(Generic<Int>().invoke(3))

            class OperatorOnly {
                operator fun invoke(): Int = 9
            }
            println(OperatorOnly()())
        }
        """

        let context = try semaContext(from: source)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, Comment(rawValue: "Unexpected diagnostics: \(errors)"))
    }

    @Test
    func functionNTypesCanBeNamedThroughArity255() throws {
        let typeArguments = Array(repeating: "*", count: 256).joined(separator: ", ")
        let source = "fun matches(value: Any): Boolean = value is Function255<\(typeArguments)>"

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, Comment(rawValue: "Unexpected diagnostics: \(errors)"))

        let sema = try #require(context.sema)
        let function255 = try #require(sema.types.functionNInterfaceSymbols[255])
        #expect(sema.types.nominalFunctionInterfaceShape(of: function255)?.arity == 255)
        #expect(sema.types.functionNInterfaceSymbols[254] == nil)
    }
}

@Suite
struct FunctionParameterDefaultArgumentTests {
    private let declarations = """
    fun interface Operation { fun apply(value: Char): Int }
    object CharOperation : Operation { override fun apply(value: Char): Int = value.code }
    fun Operation(value: Int = 0, block: (String) -> Int): Operation = CharOperation
    fun order(a: Int, b: Int, c: Int) = a + b + c
    fun spread(a: Int, b: IntArray) = b.size
    fun l(f: (String) -> String, g: (String) -> String = { it }) = f("x")
    fun f(x: Int, g: (Int) -> Int = { it }): Int = g(x)
    fun h(x: Int, g: (Int) -> Int = { it }, k: Int = 9): Int = g(x) + k
    fun both(f: (String) -> String = { "f" }, g: (String) -> String = { "g" }) = f(g("x"))
    fun shaped(f: (String) -> String = { it }, g: (Int) -> Int = { it }) = f("x")
    fun <T> generic(x: T, f: (T) -> String, g: (T) -> String = { "default" }) = f(x)
    class E(val x: Int, val g: (Int) -> Int = { it })
    class J(val s: String, val f: (String) -> String, val k: Int = 0)
    class K(val s: String, val g: (String) -> String = { it }, val f: (String) -> String)
    class L(val f: (String) -> String, val g: (String) -> String = { it })
    class M(val f: (String) -> String, val g: ((String) -> String)? = null)
    class N(val xs: List<String>, val g: (String) -> String = { it })
    class O(val xs: List<String>, val n: Int, val g: (String) -> String = { it })
    class Choice<T>(val choices: List<T>, val toVariant: (String) -> T, val variantToString: (T) -> String = { "default" })
    class Host {
        fun call(f: (String) -> String, g: (String) -> String = { it }) = f("x")
    }
    fun Host.extension(f: (String) -> String, g: (String) -> String = { it }) = f("x")
    """

    private let validCalls = [
        "Operation { it.length }", "Operation(block = { it.length })",
        "order(a = 1, b = 2, 3)", "l(fn)", "l({ it + \"!\" })", "l(::identity)", "l(f = fn)",
        "f(1)", "h(2)", "E(1)", "N(listOf(\"a\"))", "O(listOf(\"a\"), 5)",
        "J(\"a\", fn)", "K(\"a\", f = fn)", "L(fn)", "L({ it })", "M(fn)", "M({ it })",
        "generic(\"x\", fn)", "generic(\"x\", { it })", "generic<String>(\"x\", fn)",
        "Choice(listOf(\"a\"), fn)", "Choice(listOf(\"a\"), { it })", "Choice<String>(listOf(\"a\"), fn)",
        "Host().call(fn)", "Host().call({ it })", "Host().extension(fn)",
        "host?.call(fn)", "Host().call(f = fn) { it }",
        "shaped({ it + \"!\" })", "shaped { it + 1 }", "both(f = fn, fn)",
        "both(fn)", "both({ it })", "both { it }", "both() { it }", "both label@ { it }",
        "K(\"a\") { it }", "generic(\"x\", fn) { it }",
    ]

    @Test
    func acceptsValidCalls() throws {
        let ctx = try semaContext(from: declarations + "\n" + """
        fun identity(s: String): String = s
        fun test() {
            val fn: (String) -> String = { it + "!" }
            val host: Host? = Host()
            \(validCalls.joined(separator: "\n"))
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // The issue's unparenthesized reproducer binds g and leaves required f missing in Kotlin.
    @Test
    func rejectsInvalidCalls() throws {
        let calls = ["l { it + \"!\" }", "L { it }", "l()", "l({ 1 })", "both(g = { it }, { it })",
                     "order(b = 2, a = 1, 3)", "spread(a = 1, *intArrayOf(2))"]
        var source = declarations
        var ranges: [Range<Int>] = []
        for (index, call) in calls.enumerated() {
            let start = source.utf8.count
            source += "\nfun invalid\(index)() { \(call) }\n"
            ranges.append(start..<source.utf8.count)
        }
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)])
        for (call, range) in zip(calls, ranges) {
            let code = switch call {
            case "l { it + \"!\" }", "L { it }", "l()": "KSWIFTK-SEMA-0480"
            case "l({ 1 })": "KSWIFTK-SEMA-0469"
            default: "KSWIFTK-SEMA-0002"
            }
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == code && $0.primaryRange.map { range.contains($0.start.offset) } == true
            }, "Expected \(code) for \(call): \(ctx.diagnostics.diagnostics)")
        }
    }
}

@Suite("Function subtype generated binding")
struct FunctionSubtypeGeneratedTests {
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // countsEqual+suspendEqual+nullabilityOk (bits 1-3 = 14), covariant, one contravariant param -> accepted
        let input = FunctionSubtypeInput(words: [14, 1, 1, 1])
        #expect(LeanParser.runScan(input)?.accepted == 1)
        // callableReferenceMismatch bit set -> rejected
        let mismatch = FunctionSubtypeInput(words: [15, 1, 1, 1])
        #expect(LeanParser.runScan(mismatch)?.accepted == 0)
    }
}

@Suite("Function subtype planner")
struct FunctionSubtypePlannerTests {
    @Test("Authoritative decision matches fallback on deterministic random inputs")
    func parityWithFallback() {
        var state: UInt64 = 0xFACE
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let mismatch = next() % 4 == 0
            let countsEqual = next() % 4 != 0
            let suspendEqual = next() % 4 != 0
            let nullabilityOk = next() % 4 != 0
            let paramCount = Int(next() % 4)
            let params = (0..<paramCount).map { _ in next() % 2 == 0 }
            let ret = next() % 2 == 0
            let lean = LeanFunctionSubtypePlanner.accepted(
                callableReferenceMismatch: mismatch, countsEqual: countsEqual,
                suspendEqual: suspendEqual, nullabilityOk: nullabilityOk,
                paramContravariant: params, returnCovariant: ret
            )
            let legacy = LeanFunctionSubtypePlanner.fallback(
                callableReferenceMismatch: mismatch, countsEqual: countsEqual,
                suspendEqual: suspendEqual, nullabilityOk: nullabilityOk,
                paramContravariant: params, returnCovariant: ret
            )
            #expect(lean == legacy, "\(mismatch) \(countsEqual) \(params) \(ret)")
        }
    }

    @Test("Contravariant parameter and covariant return flips change the verdict")
    func directionProperties() {
        #expect(LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [true], returnCovariant: true
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [false], returnCovariant: true
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: false, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [true], returnCovariant: false
        ))
        #expect(!LeanFunctionSubtypePlanner.accepted(
            callableReferenceMismatch: true, countsEqual: true, suspendEqual: true,
            nullabilityOk: true, paramContravariant: [], returnCovariant: true
        ))
    }
}

private extension LeanFunctionSubtypePlanner {
    static func fallback(
        callableReferenceMismatch: Bool,
        countsEqual: Bool,
        suspendEqual: Bool,
        nullabilityOk: Bool,
        paramContravariant: [Bool],
        returnCovariant: Bool
    ) -> Bool {
        !callableReferenceMismatch && countsEqual && suspendEqual && nullabilityOk
            && paramContravariant.allSatisfy { $0 } && returnCovariant
    }
}

@Suite
struct FunctionTypeIsCheckTests {
    @Test
    func testErasedFunctionChecksEmitErrorsInsteadOfUnresolvedCalls() throws {
        let source = """
        typealias Action = (Int) -> Int
        fun plain(x: Any) = x is (Int) -> Int
        fun negated(x: Any) = x !is (Int) -> Int
        fun suspended(x: Any) = x is suspend (Int) -> Int
        fun receiver(x: Any) = x is Int.() -> Int
        fun suspendReceiver(x: Any) = x is suspend Int.() -> Int
        fun nullable(x: Any?) = x is ((Int) -> Int)?
        fun nested(x: Any) = x is (Int) -> (Int) -> Int
        fun alias(x: Any) = x is Action
        fun branch(x: Any) = when (x) { is (Int) -> Int -> true; else -> false }
        fun negatedBranch(x: Any) = when (x) { !is suspend (Int) -> Int -> true; else -> false }
        fun narrowedResult(x: (Int) -> Any) = x is (Int) -> Int
        """
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-ERASED-TYPE", count: 11)], includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 11)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-ERASED-TYPE" })
        #expect(errors.allSatisfy { $0.message.contains("Cannot check for instance of erased type") })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let checks = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case .isCheck = expr { return true }
            return false
        }
        #expect(checks.count == 11)
        for check in checks {
            let target = try #require(sema.bindings.isCheckTargetType(for: check))
            guard case .functionType = sema.types.kind(of: target) else {
                Issue.record("The check target should resolve to a function type")
                continue
            }
            #expect(sema.bindings.exprType(for: check) == sema.types.booleanType)
        }
    }

    @Test
    func testSuppressedErasedSuspendChecksDoNotHideUnsuppressedChecks() throws {
        let source = """
        @Suppress("CANNOT_CHECK_FOR_ERASED")
        fun suppressed(x: Any) = x is suspend (Int) -> Int
        fun known(x: suspend (Int) -> Int) = x is suspend (Int) -> Int
        fun unknown(x: Any) = x is suspend (Int) -> Int
        """
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-ERASED-TYPE", count: 1)], includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-ERASED-TYPE")
    }

    @Test
    func testKnownFunctionSignaturesDoNotRequireErasedChecks() throws {
        let source = """
        typealias Action = (Int) -> Int
        fun plain(x: (Int) -> Int) = x is (Int) -> Int
        fun negated(x: (Int) -> Int) = x !is (Int) -> Int
        fun suspended(x: suspend (Int) -> Int) = x is suspend (Int) -> Int
        fun receiver(x: Int.() -> Int) = x is Int.() -> Int
        fun suspendReceiver(x: suspend Int.() -> Int) = x is suspend Int.() -> Int
        fun nullable(x: ((Int) -> Int)?) = x is (Int) -> Int
        fun nullableTarget(x: ((Int) -> Int)?) = x is ((Int) -> Int)?
        fun nested(x: (Int) -> (Int) -> Int) = x is (Int) -> (Int) -> Int
        fun alias(x: Action) = x is Action
        fun widenedResult(x: (Int) -> Int) = x is (Int) -> Any
        fun branch(x: (Int) -> Int) = when (x) { is (Int) -> Int -> true; else -> false }
        fun negatedBranch(x: (Int) -> Int) = when (x) { !is (Int) -> Int -> true; else -> false }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, Comment(rawValue: "\(ctx.diagnostics.diagnostics)"))
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ERASED-TYPE" })
    }

    @Test
    func testSuspendFunctionSupertypeIsChecksRespectArity() throws {
        let source = """
        import kotlin.coroutines.*

        class C : suspend () -> Unit {
            override suspend fun invoke() {}
        }

        interface I : suspend () -> Unit
        fun interface FI : suspend () -> Unit
        interface I2 : suspend (Int) -> Unit, suspend (Int, Int) -> Unit

        @Suppress("INCOMPATIBLE_TYPES", "IMPOSSIBLE_IS_CHECK_ERROR")
        fun checks(c: C, i: I, fi: FI, i2: I2): Boolean {
            val c0 = c is SuspendFunction0<*>
            val c1 = c is SuspendFunction1<*, *>
            val i0 = i is SuspendFunction0<Unit>
            val i1 = i is SuspendFunction1<*, *>
            val fi0 = fi is SuspendFunction0<Unit>
            val fi1 = fi is SuspendFunction1<*, *>
            val i2a = i2 is SuspendFunction1<*, *>
            val i2b = i2 is SuspendFunction2<*, *, *>
            val i2c = i2 is SuspendFunction3<*, *, *, *>
            return c0 && !c1 && i0 && !i1 && fi0 && !fi1 && i2a && i2b && !i2c
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, Comment(rawValue: "\(ctx.diagnostics.diagnostics)"))
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ERASED-TYPE" })
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0415" })
        }
    }
}

@Suite
struct FunctionTypedLocalLambdaCallTests {
    private func assertNoSemaErrors(_ source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func lambdaParameterShadowsSameNamedTopLevelFunction() throws {
        try assertNoSemaErrors("""
        fun next(a: String): Int = 1
        fun app(m: (() -> Int) -> Int): Int = 0
        fun main() { app { next -> next() } }
        """)
    }

    @Test
    func implicitItInLambdaPassedToFunctionTypedParameter() throws {
        try assertNoSemaErrors("""
        fun main() { val k: ((Int) -> Int) -> Int = { f -> f(2) }; k { it * 5 } }
        """)
    }

    @Test
    func laterDeclaredAliasInsideFunctionTypeAlias() throws {
        try assertNoSemaErrors("""
        typealias Mw = ((Name) -> Name) -> (Name) -> Name
        typealias Name = String
        fun go(m: Mw): Name = m { it }("q")
        fun main() {
            val m: Mw = { nx -> { x -> nx(x) + "#" } }
            go(m)
        }
        """)
    }
}
