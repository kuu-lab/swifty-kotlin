@testable import CompilerTestSupport
import Testing

@Suite
struct ListAsReversedDeclarationTests {
    @Test
    func sequenceDoesNotAcquireAListReversalView() throws {
        _ = try semaContext(from: """
        fun view(values: Sequence<Int>): Sequence<Int> = values.asReversed()
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func mutableViewRequiresADeclaration() throws {
        _ = try semaContext(from: """
        fun view(values: MutableList<Int>): MutableList<Int> = values.asReversed()
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func mutableReceiverCanSelectTheMoreSpecificDeclaredReturnType() throws {
        _ = try semaContext(from: """
        private fun <T> List<T>.asReversed(): List<T> = this
        private fun <T> MutableList<T>.asReversed(): MutableList<T> = this

        fun readOnly(values: List<Int>): List<Int> = values.asReversed()
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.asReversed()
        fun optional(values: MutableList<Int>?): MutableList<Int>? = values?.asReversed()
        """, includeStdlib: false)
    }
}
