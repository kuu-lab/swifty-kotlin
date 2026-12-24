#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionAsSequenceBootstrapTests {
    @Test(arguments: [
        ("Iterable<Int>", "."), ("Collection<Int>", "."), ("Sequence<Int>", "."),
        ("Iterable<Int>?", "?."), ("Sequence<Int>?", "?."),
    ])
    func withoutAnImplementationReportsAnUnresolvedMember(receiver: String, operatorToken: String) throws {
        let ctx = try semaContext(from: """
        fun probe(v: \(receiver)) = v\(operatorToken)asSequence()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test(arguments: ["List<Int>", "MutableList<Int>", "Array<Int>", "LongArray"])
    func existingNativeBootstrapCallsStillResolve(receiver: String) throws {
        let ctx = try kirContext(from: """
        fun probe(v: \(receiver)) = v.asSequence()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        _ = try #require(ctx.kir)
    }

    @Test
    func explicitIterableExtensionStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: """
        fun probe(value: Iterable<Int>): String {
            fun Iterable<Int>.asSequence(): String = "lexical"
            return value.asSequence()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
