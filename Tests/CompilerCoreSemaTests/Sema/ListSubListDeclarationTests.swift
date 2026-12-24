@testable import CompilerTestSupport
import Testing

@Suite
struct ListSubListDeclarationTests {
    @Test
    func doesNotInventSubListWithoutAnAvailableDeclaration() throws {
        _ = try semaContext(from: """
        fun readOnly(values: List<Int>): List<Int> = values.subList(0, 1)
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.subList(0, 1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func usesVisibleExtensionWhenThereIsNoApplicableMember() throws {
        _ = try semaContext(from: """
        private fun List<Int>.subList(label: String): String = label
        fun select(values: List<Int>): String = values.subList(label = "lexical")
        """, includeStdlib: false)
    }
}
