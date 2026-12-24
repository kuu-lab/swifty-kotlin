@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFunctionScopeTests {
    private static let range = "package kotlin.ranges; class IntRange"
    private static let extensionSource = """
    package other

    fun IntRange.take(n: Int): String = "user"
    """

    @Test
    func doesNotSelectUnimportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        fun check(range: IntRange): String = range.take(1)
        """], expecting: [.anySeverity("KSWIFTK-SEMA-0469")])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
    }

    @Test
    func selectsExplicitlyImportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        import other.take
        fun check(range: IntRange): String = range.take(1)
        """])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(sema.symbols.functionSignature(for: extensionSymbol)?.returnType == sema.types.stringType)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
    }
}
