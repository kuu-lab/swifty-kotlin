@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringHOFInferenceLeanTests {
    @Test
    func checksStringHOFTypesAndDiagnostics() throws {
        _ = try semaContext(
            from: """
            fun <R> generic(s: String, transform: (Char) -> R): List<R> =
                s.map { transform(it) }

            inline fun <R> onString(transform: (Char) -> R, s: String): List<R> =
                s.map { transform(it) }

            fun chars(s: String): List<Char> = s.map { it }
            fun indexed(s: String): List<Int> = s.mapIndexed { index, char -> index + char.code }
            fun safe(s: String?): List<Int>? = s?.map { it.code }

            fun code(c: Char): Int = c.code
            fun reference(s: String): List<Int> = s.map(::code)
            fun placeholder(s: String): List<Int> = s.map<_> { it.code }

            fun notNull(s: String) {
                val inferred = s.mapNotNull { if (it == 'a') null else it.code }
                val first: Int = inferred.first()
                val explicit = s.mapNotNull<Number> { if (it == 'a') null else it.code }
                val numbers: List<Number> = explicit
            }

            fun search(s: String): Int = s.indexOfFirst { it.isDigit() } + s.indexOfLast { it.isDigit() }
            fun trim(s: String): String = s.trimStart { it.isWhitespace() }.trimEnd { it.isWhitespace() }
            fun take(s: String): String = s.takeWhile { it.isLetter() }.dropWhile { it.isDigit() }

            fun zip(s: CharSequence): List<Int> =
                s.zipWithNext<Int> { first, second -> first.code + second.code }
            fun nullableZip(s: String?): List<Int>? =
                s?.zipWithNext<_> { first, second -> first.code + second.code }

            fun windows(s: String): List<Int> = s.windowed<Int>(2) { it.length }
            fun windowSequence(s: CharSequence): Sequence<Int> =
                s.windowedSequence<_>(size = 2, partialWindows = true) { it.length }

            fun wrongResult(s: String, value: Any?): List<Int> = s.map { value }
            fun wrongArity(s: String) = s.map<Int, Char> { it.code }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0469", containing: "Return type mismatch"),
                .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
            ],
            includeStdlib: true
        )
    }

    @Test
    func distinguishesExplicitTypesPlaceholdersAndInvalidArity() throws {
        let map = try #require(LeanParser.stringHOFPlan(
            name: "mapNotNull", argumentCount: 1, isString: true, isStringLike: false,
            typeArgumentCount: 1, hasExplicitType: true, hasExpectedType: false
        ))
        #expect(map.element == .explicit)
        #expect(map.lambdaResult == .nullableAny)
        #expect(map.refineLambdaArgument)
        #expect(!map.replaceUnconstrainedResult)

        let placeholder = try #require(LeanParser.stringHOFPlan(
            name: "mapNotNull", argumentCount: 1, isString: true, isStringLike: false,
            typeArgumentCount: 1, hasExplicitType: false, hasExpectedType: false
        ))
        #expect(placeholder.element == .nonNullBody)
        #expect(!placeholder.replaceUnconstrainedResult)

        let invalid = try #require(LeanParser.stringHOFPlan(
            name: "zipWithNext", argumentCount: 1, isString: false, isStringLike: true,
            typeArgumentCount: 2, hasExplicitType: true, hasExpectedType: false
        ))
        #expect(invalid.invalidTransformTypeArguments)
        #expect(LeanParser.stringHOFPlan(
            name: "zipWithNext", argumentCount: 0, isString: true, isStringLike: true,
            typeArgumentCount: 0, hasExplicitType: false, hasExpectedType: false
        ) == nil)
        #expect(LeanParser.stringHOFPlan(
            name: "map", argumentCount: 1, isString: false, isStringLike: true,
            typeArgumentCount: 0, hasExplicitType: false, hasExpectedType: false
        ) == nil)
    }
}
