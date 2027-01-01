#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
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
            bundledStdlibFiles: ["kotlin/Annotation.kt"],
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

    @Test func genericNestedReturnsPreferTheUnannotatedDeclarationOnATie() throws {
        _ = try customAnnotatedContext(
            """
            interface Left<out T>
            interface Right<out T>
            class Both : Left<String>, Right<String>
            class RightOnly : Right<String>

            fun <T, R> dispatchValue(seed: T, block: (T) -> Left<R>): Int = 1

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R> dispatchValue(seed: T, block: (T) -> Right<R>): String = "right"

            fun testBoth(): Int = dispatchValue(0) { Both() }
            fun testRight(): String = dispatchValue(0) { RightOnly() }
            """,
        )
    }

    @Test func genericNestedReturnsRemainAmbiguousWhenBothAreAnnotated() throws {
        _ = try customAnnotatedContext(
            """
            interface Left<out T>
            interface Right<out T>
            class Both : Left<String>, Right<String>

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R> dispatchValue(seed: T, block: (T) -> Left<R>): Int = 1

            @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R> dispatchValue(seed: T, block: (T) -> Right<R>): String = "right"

            fun testBoth() { dispatchValue(0) { Both() } }
            """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)]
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

@Suite
struct PropertyReferenceLambdaReturnOverloadTests {
    @Test
    func propertyReferenceSelectsComparableOverloadByItsValueType() throws {
        _ = try semaContext(
            from: """
            import kotlin.experimental.ExperimentalTypeInference

            data class P(val n: Int)
            fun lenOf(p: P): Int = p.n

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.pick(selector: (T) -> Double): Double = 0.0

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R : Comparable<R>> Iterable<T>.pick(selector: (T) -> R): R = selector(first())

            fun probe(ps: List<P>, words: List<String>) {
                val byProperty: Int = ps.pick(P::n)
                val byFunction: Int = ps.pick(::lenOf)
                val byLambda: Double = ps.pick { it.n.toDouble() }
                val byMemberProperty: Int = words.pick(String::length)
            }
            """,
            includeStdlib: true
        )
    }

    @Test
    func propertyReferenceInGenericComparableCallKeepsItsValueType() throws {
        _ = try semaContext(
            from: """
            data class P(val n: Int)
            fun <T, R : Comparable<R>> Iterable<T>.top(selector: (T) -> R): R = selector(first())
            fun probe(ps: List<P>) {
                val n: Int = ps.top(P::n)
            }
            """,
            includeStdlib: true
        )
    }
}
#endif
