#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OuterValCaptureLayoutTests {
    @Test(arguments: [
        "fun t() = object { fun q() = computed + stored }.q()",
        "fun t(): Int { class L { fun q() = computed + stored }; return L().q() }",
    ])
    func outerValsAreReadThroughOneCapturedReceiver(member: String) throws {
        let context = try kirContext(from: """
        class Outer {
            val computed: Int get() = 1
            val stored = 2
            \(member)
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let symbols = sema.symbols.allSymbols()
        let vals = symbols.filter {
            $0.kind == .property && ["computed", "stored"].contains(context.interner.resolve($0.name))
        }.map(\.id)
        try #require(vals.count == 2)
        let captures = symbols.map { sema.bindings.objectLiteralCaptureSymbols(for: $0.id) }
            .filter { !$0.isEmpty }
        try #require(captures.count == 1)
        #expect(captures[0].count == 1)
        #expect(Set(captures[0]).isDisjoint(with: vals))
    }
}
#endif
