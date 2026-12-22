@testable import CompilerTestSupport
import Testing

@Suite
struct ListTakeLastWhileDeclarationTests {
    @Test
    func doesNotInventATakeLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.takeLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.takeLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.takeLastWhile(label = "local")
        """, includeStdlib: false)
    }
}
