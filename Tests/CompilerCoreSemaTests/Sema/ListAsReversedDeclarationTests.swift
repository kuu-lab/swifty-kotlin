@testable import CompilerTestSupport
import Testing

@Suite
struct ListAsReversedDeclarationTests {
    @Test
    func sequenceDoesNotAcquireAListReversalView() throws {
        _ = try semaContext(from: """
        fun view(values: Sequence<Int>): Sequence<Int> = values.asReversed()
        """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
    }
}
