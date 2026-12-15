@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableIntersectionInvocationTests {
    @Test
    func functionInterfaceImplementationsRemainCallableThroughFunctionTypes() throws {
        let ctx = try semaContext(from: """
        fun interface KRunnable {
            fun invoke()
        }

        fun interface KBoolean {
            fun invoke(b: Boolean)
        }

        fun useFunInterface(fn: KRunnable) { fn.invoke() }
        fun useFunInterfacePredicate(fn: KBoolean) { fn.invoke(true) }

        fun <T> testIntersection(x: T) where T : () -> Unit, T : (Boolean) -> Unit {
            useFunInterface(x)
            useFunInterfacePredicate(x)
        }

        var result = ""

        object Test : () -> Unit, (Boolean) -> Unit {
            override fun invoke() { result += "O" }
            override fun invoke(p1: Boolean) { if (p1) result += "K" }
        }

        fun interface KRunnableSubtype {
            fun invoke()
        }

        object OK : () -> Unit {
            override fun invoke() { result = "OK" }
        }

        fun useSubtype(fn: KRunnableSubtype) { fn.invoke() }

        fun exercise() {
            testIntersection(Test)
            useSubtype(OK)
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func functionTypeRemainsCallableAfterKFunctionCast() throws {
        let ctx = try semaContext(from: """
        fun render(value: Boolean): String = value.toString()
        fun applyOp(op: (Int) -> Int): Int = op(1)
        fun main() {
            val reference: (Boolean) -> Any = ::render
            val reflected = reference as kotlin.reflect.KFunction<*>
            val result = reference(true)
            val name = reflected.name

            val higherOrder: ((Int) -> Int) -> Int = ::applyOp
            val higherReflected = higherOrder as kotlin.reflect.KFunction<*>
            val number = higherOrder { it + 1 }
            val higherName = higherReflected.name
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func multiBoundTypeParameterSatisfiesFunctionBound() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KCallable

        class Assert<T>(val v: T)
        fun <T, R> Assert<T>.having(name: String?, callable: (T) -> R): Assert<R> = Assert(callable(v))

        fun <T, R, F> Assert<T>.having(callable: F): Assert<R> where F : (T) -> R, F : KCallable<R> =
            having(callable.name, callable)

        fun checked(): Assert<Int> = Assert(1).having(Int::inc)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func multiBoundTypeParameterRejectsMismatchedFunctionShape() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KCallable

        fun <T, R> takesPair(callable: (T, T) -> R) = Unit
        fun <T, R, F> use(callable: F) where F : (T) -> R, F : KCallable<R> =
            takesPair(callable)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "(T) -> R bound must not satisfy (T, T) -> R")
    }

    @Test(arguments: [
        """
        fun render(value: Boolean): String = value.toString()
        fun test() {
            val reference: (Boolean) -> String = ::render
            val reflected = reference as kotlin.reflect.KFunction<*>
            reference(1)
        }
        """,
        """
        fun test(value: Any) {
            val reflected = value as kotlin.reflect.KFunction<*>
            value(1)
        }
        """,
    ])
    func rejectsInvalidInvocationAfterCast(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected rejection: \(source)")
    }
}

@Suite
struct CallableRefSamConversionTests {

    @Test func testCallableRefPassedToFunInterfaceParameter() throws {
        let source = """
        fun interface Transformer {
            fun transform(s: String): Int
        }

        fun transformImpl(s: String): Int = s.length

        fun apply(t: Transformer): Int = t.transform("hello")

        fun main() {
            println(apply(::transformImpl))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Callable reference passed to a fun interface parameter should type-check, got: \(errors)"
        )
    }

    @Test func testCallableRefSamConstructor() throws {
        let source = """
        fun interface Transformer {
            fun transform(s: String): Int
        }

        fun transformImpl(s: String): Int = s.length

        fun main() {
            val t = Transformer(::transformImpl)
            println(t.transform("hello"))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Callable reference in a SAM constructor should type-check, got: \(errors)"
        )
    }

    @Test func testSamConstructorPropertyReferenceGetCall() throws {
        let source = """
        fun interface SamInterface {
            fun accept(): String
        }

        val prop: () -> String = { "OK" }

        fun main() {
            val sam = SamInterface(::prop.get())
            println(sam.accept())
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "SAM constructor with a ::prop.get() argument should type-check, got: \(errors)"
        )
    }

    @Test func testSamConstructorInvokedConstructorReference() throws {
        let source = """
        fun interface SamInterface {
            fun Int.accept(): String
        }

        class A: Int.() -> String {
            override fun invoke(p1: Int): String {
                return "O"
            }
        }

        val a = SamInterface((::A)())

        fun main() {
            with(a) {
                println(1.accept())
            }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "SAM constructor with a (::A)() argument should type-check, got: \(errors)"
        )
    }

    @Test func testSamConstructorFunctionValueReceiverSam() throws {
        let source = """
        fun interface SamInterface {
            fun Int.accept(): String
        }

        fun main() {
            val f: Int.() -> String = { "v" }
            val sam = SamInterface(f)
            with(sam) {
                println(1.accept())
            }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "SAM constructor with a function-value argument for a receiver SAM should type-check, got: \(errors)"
        )
    }

    @Test func testSamConstructorFunctionValueMismatchRejected() throws {
        let source = """
        fun interface SamInterface {
            fun accept(a: Int, b: Int): String
        }

        fun main() {
            val f: (Int) -> String = { "x" }
            val sam = SamInterface(f)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(
            !errors.isEmpty,
            "SAM constructor with an incompatible function value should fail type-checking"
        )
    }

    @Test func testFunctionSupertypeSamSubtypeArgumentIsNotConverted() throws {
        let source = """
        fun interface Foo : () -> Int

        fun id(foo: Foo): Any = foo

        fun main() {
            val already = object : Foo {
                override fun invoke(): Int = 42
            }
            val function: () -> Int = { 1 }
            id(already)
            id(function)
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var argumentsByName: [String: ExprID] = [:]
        for index in ast.arena.exprs.indices {
            let call = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, arguments, _)? = ast.arena.expr(call),
                  case let .nameRef(calleeName, _)? = ast.arena.expr(callee),
                  ctx.interner.resolve(calleeName) == "id",
                  let argument = arguments.first,
                  case let .nameRef(argumentName, _)? = ast.arena.expr(argument.expr)
            else { continue }
            argumentsByName[ctx.interner.resolve(argumentName)] = argument.expr
        }
        let already = try #require(argumentsByName["already"])
        let function = try #require(argumentsByName["function"])
        #expect(!sema.bindings.isSamConversion(already))
        #expect(sema.bindings.isSamConversion(function))
    }
}

@Suite
struct CallableTypeParameterVarianceTests {
    private func check(_ source: String) throws -> CompilationContext {
        let input = "/virtual/callable-type-parameter-variance.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test(arguments: [
        "fun <in T> f(value: T): T = value",
        "fun <out T> f(): T? = null",
        "fun <A, out B> f(value: A): A = value",
        "class C { fun <in T> f(value: T): T = value }",
        "interface C { fun <out T> f(): T? }",
        "object C { fun <out T> f(): T? = null }",
        "class C { companion object { fun <out T> f(): T? = null } }",
        "fun outer() { fun <in T> local(value: T): T = value }",
        "fun outer() { fun <out T> local(): T? = null }",
        "fun outer() { class Local { fun <out T> f(): T? = null } }",
        "fun outer() { val value = object { fun <in T> f(value: T): T = value } }",
        "fun <out T> T.identity(): T = this",
        "inline fun <reified out T> f(value: T): T = value",
    ])
    func rejectsVarianceOnCallableTypeParameters(source: String) throws {
        let context = try check(source)
        #expect(context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0443"
                && $0.message.contains("only allowed for type parameters of classes and interfaces")
        }, "\(source): \(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T> identity(value: T): T = value",
        "class Box<out T>(val value: T)",
        "interface Consumer<in T> { fun accept(value: T) }",
        "class Outer<out T>(val value: T) { fun <U> identity(value: U): U = value }",
        "class C { fun <T> identity(value: T): T = value }",
        "fun outer() { fun <T> local(value: T): T = value }",
        "class Box<T>(val value: T)\nval <T> Box<T>.same: T get() = value",
        "class Box<T>\nfun <T> use(value: Box<out T>) {}",
        "interface Sink<in T>\nfun <T, C : Sink<in T>> use(value: C): C = value",
        "inline fun <reified T> identity(value: T): T = value",
    ])
    func preservesValidVarianceAndInvariantCallables(source: String) throws {
        let context = try check(source)
        #expect(!context.diagnostics.hasError, "\(source): \(context.diagnostics.diagnostics)")
    }

    @Test
    func preservesExistingPropertyVarianceDiagnostic() throws {
        let context = try check("val <out T> T.identity: T get() = this")
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0005" })
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0443" })
    }
}

@Suite
struct CallableValueInvocationExpectedTypeTests {
    @Test
    func genericCallArgumentUsesFunctionValueParameterType() throws {
        let source = """
        fun <T> arrayOf(vararg elements: T): Array<T> = null!!

        fun box(): String {
            val f: (Array<Any>) -> String = { "OK" }
            return f(arrayOf("x"))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let arrayOfCallID = try #require(arrayOfCall(
            in: ast,
            sourcePath: ctx.inputPath(),
            sourceManager: ctx.sourceManager,
            interner: ctx.interner
        ))
        let inferredType = try #require(sema.bindings.exprType(for: arrayOfCallID))
        guard case let .classType(arrayType) = sema.types.kind(of: inferredType) else {
            Issue.record("Expected arrayOf to infer an array type, got \(sema.types.renderType(inferredType))")
            return
        }
        #expect(arrayType.args == [.invariant(sema.types.anyType)])
    }

    @Test
    func genericCallArgumentStillRejectsInvariantArrayMismatch() throws {
        let source = """
        fun <T> arrayOf(vararg elements: T): Array<T> = null!!

        fun box(): String {
            val f: (Array<Int>) -> String = { "OK" }
            return f(arrayOf("x"))
        }
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)

        #expect(ctx.diagnostics.hasError, "Expected invariant Array<String> to be rejected for Array<Int>")
    }

    private func arrayOfCall(
        in ast: ASTModule,
        sourcePath: String,
        sourceManager: SourceManager,
        interner: StringInterner
    ) -> ExprID? {
        ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  sourceManager.path(of: range.start.file) == sourcePath,
                  case let .call(calleeID, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(calleeID),
                  interner.resolve(name) == "arrayOf"
            else {
                return nil
            }
            return exprID
        }.first
    }
}

@Suite
struct CallableValueMissingArgumentTests {

    private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
        var result: DiagnosticEngine?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            result = ctx.diagnostics
        }
        return try requireTestValue(result, "Expected diagnostics after Sema")
    }

    @Test
    func missingArgumentOnFunctionTypedValueUsesSynthesizedName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val f: (Int) -> Unit = { }
            f()
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p1'."
        }
        #expect(found, "Expected SEMA-0480 for missing function-value argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingSecondArgumentOnFunctionTypedValue() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val g: (Int, String) -> Unit = { _, _ -> }
            g(1)
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p2'."
        }
        #expect(found, "Expected SEMA-0480 for second missing function-value argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func aritySatisfiedCallOnFunctionTypedValueIsAccepted() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun main() {
            val f: (Int) -> Unit = { }
            f(1)
        }
        """)

        let found = diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0480" }
        #expect(!found, "Unexpected SEMA-0480 for arity-satisfied function-value call, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingArgumentOnCallableReferenceKeepsSynthesizedName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun two(a: Int, b: String) = "$a $b"

        fun main() {
            val h = ::two
            h(1)
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'p2'."
        }
        #expect(found, "Expected SEMA-0480 for missing callable-reference argument, got: \(diagnostics.diagnostics.map(\.code))")
    }

    @Test
    func missingArgumentOnOrdinaryCallReportsDeclaredName() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun two(a: Int, b: String) = "$a $b"

        fun main() {
            two(b = "x")
        }
        """)

        let found = diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0480" && $0.message == "No value passed for parameter 'a'."
        }
        #expect(found, "Expected SEMA-0480 naming the missing parameter, got: \(diagnostics.diagnostics.map(\.code))")
    }
}
