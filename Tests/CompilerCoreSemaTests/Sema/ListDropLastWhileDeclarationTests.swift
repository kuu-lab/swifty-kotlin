@testable import CompilerTestSupport
import Testing

@Suite
struct ListDropLastWhileDeclarationTests {
    @Test
    func doesNotInventADropLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.dropLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.dropLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.dropLastWhile(label = "local")
        """, includeStdlib: false)
    }
}
