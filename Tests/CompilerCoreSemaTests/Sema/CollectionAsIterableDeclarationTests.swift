#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionAsIterableDeclarationTests {
    @Test(arguments: ["Iterable<Int>", "List<Int>", "Sequence<Int>", "Array<Int>", "LongArray"])
    func withoutDeclarationReportsAnUnresolvedMember(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun probe(value: \(receiver)) = value.asIterable()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func explicitDeclarationStillResolvesForAnArrayReceiver() throws {
        let ctx = try semaContext(from: """
        fun probe(value: Array<String>): String {
            fun Array<String>.asIterable(): String = "lexical"
            return value.asIterable()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
