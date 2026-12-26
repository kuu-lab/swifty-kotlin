@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct OrdinaryLambdaReturnTypeLeanTests {
    private let inferenceMarker = """
    package kotlin.experimental

    annotation class ExperimentalTypeInference
    """

    @Test
    func namedLambdaSelectsTheMatchingUnannotatedFunction() throws {
        let ctx = try semaContext(from: [inferenceMarker, """
        package kotlin

        import kotlin.experimental.ExperimentalTypeInference

        annotation class OverloadResolutionByLambdaReturnType

        @ExperimentalTypeInference
        @OverloadResolutionByLambdaReturnType
        fun select(tag: Int, block: () -> Int): Int = 0

        fun select(tag: Int, block: () -> String): String = ""

        fun exercise() { select(block = { "chosen" }, tag = 0) }
        """], includeStdlib: false)

        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "select"
        }
        #expect(selected.count == 1)
        let binding = try #require(selected.first)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.returnType == sema.types.stringType)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }

    @Test
    func ordinarilyMoreSpecificReturnWinsBeforeLeanRefinement() throws {
        let ctx = try semaContext(from: [inferenceMarker, """
        package kotlin

        import kotlin.experimental.ExperimentalTypeInference

        annotation class OverloadResolutionByLambdaReturnType

        @ExperimentalTypeInference
        @OverloadResolutionByLambdaReturnType
        fun select(block: () -> String): Int = 0

        fun select(block: () -> Any): Boolean = false

        fun select(block: () -> Int): String = ""

        fun exercise() { select { "matches both" } }
        """], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "select"
        }
        #expect(selected.count == 1)
        let binding = try #require(selected.first)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.returnType == sema.types.intType)
    }

    @Test
    func equallySpecificAnnotatedReturnsRemainAmbiguous() throws {
        _ = try semaContext(from: [inferenceMarker, """
        package kotlin

        import kotlin.experimental.ExperimentalTypeInference

        annotation class OverloadResolutionByLambdaReturnType

        interface Left
        interface Right
        class Both : Left, Right

        @ExperimentalTypeInference
        @OverloadResolutionByLambdaReturnType
        fun select(block: () -> Left): Int = 0

        @ExperimentalTypeInference
        @OverloadResolutionByLambdaReturnType
        fun select(block: () -> Right): String = ""

        fun exercise() { select { Both() } }
        """], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

#if canImport(Testing)
@Suite
struct InferredFunctionReturnLeanTests {

    @Test
    func forwardDeclaredExpressionBodyInfersReturnBeforeUse() throws {
        let ctx = try semaContext(from: """
        fun consume() = read()
        fun read() = 1
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["consume", "read"] {
            let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.intType)
        }
    }

    @Test
    func mutuallyRecursiveInferredReturnsEmitOneRecursiveDiagnosticPerFunction() throws {
        _ = try semaContext(
            from: """
            fun first() = second()
            fun second() = first()
            """,
            expecting: [
                .error("KSWIFTK-SEMA-INFER", containing: "Recursive return type inference", count: 2),
            ],
            includeStdlib: false
        )
    }

    @Test
    func repeatedRecursiveReferencesDoNotDuplicateTheDiagnostic() throws {
        _ = try semaContext(
            from: """
            fun first() = choose(first(), first())
            fun choose(a: Any, b: Any): Any = a
            """,
            expecting: [
                .error("KSWIFTK-SEMA-INFER", containing: "Recursive return type inference", count: 1),
            ],
            includeStdlib: false
        )
    }

    @Test
    func rollbackReemitsASpeculativeProbeErrorExactlyOnce() throws {
        _ = try semaContext(
            from: """
            class Caller { fun call() = broken() }
            fun broken() = missing()
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0023", containing: "Unresolved function 'missing'", count: 1),
            ],
            includeStdlib: false
        )
    }
}
#endif

@Suite
struct CallableReferenceUnitCoercionTests {
    @Test
    func boundBooleanReferenceCoercesInsideGenericReceiverLambda() throws {
        let source = """
        class StringSink {
            fun add(value: String): Boolean = true
        }

        fun <T> T.apply2(block: T.() -> Unit): T {
            block()
            return this
        }

        fun use(sink: StringSink): String = "oak".apply2(sink::add)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "A bound Boolean reference should adapt to a Unit block: \(errors)")
    }

    @Test
    func boundBooleanReferenceCoercesToConcreteUnitFunctionType() throws {
        let source = """
        class StringSink {
            fun add(value: String): Boolean = true
        }

        fun consume(block: String.() -> Unit) {}
        fun use(sink: StringSink) { consume(sink::add) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func storedBooleanFunctionValueDoesNotCoerceToUnit() throws {
        let source = """
        fun consume(block: (String) -> Unit) {}
        fun returnsBoolean(value: String): Boolean = true

        fun use() {
            val callback: (String) -> Boolean = ::returnsBoolean
            consume(callback)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func storedCallableReferenceValueDoesNotCoerceToUnit() throws {
        let source = """
        fun consume(block: String.() -> Unit) {}
        fun returnsBoolean(value: String): Boolean = true

        fun use() {
            val callback = ::returnsBoolean
            consume(callback)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}
