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
            fun reorderedWindows(s: String): List<Int> =
                s.windowed(partialWindows = true, step = 2, size = 3) { it.length }
            fun windowSequence(s: CharSequence): Sequence<Int> =
                s.windowedSequence<_>(size = 2, partialWindows = true) { it.length }

            fun partitionString(s: String): Pair<String, String> = s.partition { it == 'a' }
            fun partitionSequence(s: CharSequence): Pair<CharSequence, CharSequence> = s.partition { it == 'a' }
            fun wrongPartitionResult(s: CharSequence): Pair<String, String> = s.partition { it == 'a' }

            fun wrongResult(s: String, value: Any?): List<Int> = s.map { value }
            fun wrongArity(s: String) = s.map<Int, Char> { it.code }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0469", containing: "Return type mismatch", count: 2),
                .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
            ],
            includeStdlib: true
        )
    }

}
