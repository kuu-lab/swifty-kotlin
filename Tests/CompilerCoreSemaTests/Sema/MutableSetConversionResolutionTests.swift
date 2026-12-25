@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableSetConversionResolutionTests {
    @Test func mutableSetConversionsRequireDeclaredFunctionsWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun sequence(values: Sequence<Int>) = values.toMutableSet()
        fun <S : Sequence<Int>> bounded(values: S) = values.toMutableSet()
        fun iterable(values: Iterable<Int>) = values.toMutableSet()
        fun collection(values: Collection<Int>) = values.toMutableSet()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
    }

    @Test func lexicalMutableSetConversionKeepsItsDeclaredResultWithoutStdlib() throws {
        _ = try semaContext(from: """
        private fun Sequence<Int>.toMutableSet(): String = "local"
        fun lexical(values: Sequence<Int>?): String? = values?.toMutableSet()
        """, includeStdlib: false)
    }
}
