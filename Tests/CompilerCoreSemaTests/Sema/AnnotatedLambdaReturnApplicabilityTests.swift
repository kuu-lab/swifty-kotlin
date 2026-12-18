#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotatedLambdaReturnApplicabilityTests {
    private func customAnnotatedContext(
        _ source: String,
        expecting: [ExpectedDiagnostic] = [],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> CompilationContext {
        try semaContext(
            from: [
                """
                package kotlin
                import kotlin.reflect.KClass
                annotation class OptIn(vararg val markerClass: KClass<out Annotation>)
                annotation class OverloadResolutionByLambdaReturnType
                """,
                """
                package kotlin.experimental
                annotation class ExperimentalTypeInference
                """,
                "import kotlin.OverloadResolutionByLambdaReturnType\n" + source,
            ],
            expecting: expecting,
            includeStdlib: false,
            sourceLocation: sourceLocation
        )
    }

    @Test func oneLambdaLiteralWithAnAlreadyTypedFunctionArgument() throws {
        _ = try customAnnotatedContext(
            """
            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun deriveValue(transform: (Int) -> Int, initializer: () -> Int): Int =
                transform(initializer())

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun deriveValue(transform: (Int) -> String, initializer: () -> Int): String =
                transform(initializer())

            fun test(): String {
                val typedInitializer: () -> Int = { 3 }
                return deriveValue({ it.toString() }, typedInitializer)
            }
            """,
        )
    }

    @Test func equallyApplicableLambdaReturnsPreferTheUnannotatedDeclaration() throws {
        _ = try customAnnotatedContext(
            """
            interface Left
            interface Right
            class Both : Left, Right

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun dispatchValue(block: () -> Left): Int = 1

            fun dispatchValue(block: () -> Right): String = "right"

            fun testBoth(): String = dispatchValue { Both() }
            fun testBottom(fail: () -> Nothing): String = dispatchValue { fail() }
            """,
        )
    }

    @Test func annotationDoesNotDemoteAnOrdinarilyMoreSpecificCandidate() throws {
        _ = try customAnnotatedContext(
            """
            fun selectValue(block: () -> Any): Int = 1

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun selectValue(block: () -> String): String = "specific"

            fun test(): String = selectValue { "hello" }
            """,
        )
    }

    @Test func ordinaryWinnerIsNotReplacedByAnOverloadWithAWiderLambdaResult() throws {
        _ = try customAnnotatedContext(
            """
            interface BaseResult
            interface PreferredResult : BaseResult

            fun pickSpecificValue(block: () -> BaseResult): Int = 1

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun pickSpecificValue(block: () -> PreferredResult): String = "specific"

            fun test(wide: BaseResult) = pickSpecificValue { wide }
            """,
            expecting: [.error("KSWIFTK-SEMA-0473")]
        )
    }
}

@Suite
struct AnnotatedLambdaReturnStdlibTests {
    @Test func numericAndContainerReturnsFromStdlibDeclarations() throws {
        _ = try semaContext(from: [
            """
            fun numeric(input: List<String>) {
                val small = input.sumOf { it.length }
                val large = input.sumOf { it.length.toLong() }
                val fractional = input.sumOf { it.length.toDouble() }
                val intResult: Int = small
                val longResult: Long = large
                val doubleResult: Double = fractional
            }

            fun containers(input: List<String>) {
                val iterableResult = input.flatMap { listOf(it.length) }
                val sequenceResult = input.flatMap { sequenceOf(it) }
                val ints: List<Int> = iterableResult
                val strings: List<String> = sequenceResult
            }
            """,
        ], includeStdlib: true)
    }
}
#endif
