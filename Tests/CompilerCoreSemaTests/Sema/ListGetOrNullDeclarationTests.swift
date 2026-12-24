@testable import CompilerTestSupport
import Testing

@Suite
struct ListGetOrNullDeclarationTests {
    @Test
    func doesNotInventAGetOrNullDeclaration() throws {
        _ = try semaContext(from: """
        fun access(values: List<Int>): Int? = values.getOrNull(0)
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func usesTheVisibleOverloadsParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.getOrNull(label: String): String = label
        fun access(values: List<Int>): String = values.getOrNull(label = "local")
        """, includeStdlib: false)
    }
}
