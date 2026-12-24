@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ThrowableCatchIdentityTests {
    @Test
    func catchAllClassificationRequiresTheCanonicalThrowableNominal() throws {
        let ctx = try semaContext(from: """
        package shadow
        class Throwable
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let canonicalID = try #require(ctx.symbol("kotlin.Throwable"))
        let shadowID = try #require(ctx.symbol("shadow.Throwable"))
        let canonical = try #require(sema.symbols.symbol(canonicalID))
        let shadow = try #require(sema.symbols.symbol(shadowID))
        #expect(canonical.name == shadow.name)
        let known = KnownCompilerNames(interner: ctx.interner)
        let canonicalCatchAll = known.isThrowableCatchAllSymbol(canonical)
        let shadowCatchAll = known.isThrowableCatchAllSymbol(shadow)
        #expect(canonicalCatchAll)
        #expect(!shadowCatchAll)
    }
}
