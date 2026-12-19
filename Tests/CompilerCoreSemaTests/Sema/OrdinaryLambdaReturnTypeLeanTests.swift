@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
