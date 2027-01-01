@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharSourcePredicateOwnershipTests {
    @Test(arguments: ["isISOControl", "isJavaIdentifierPart", "isJavaIdentifierStart", "isTitleCase"])
    func noStdlibDoesNotInventLibraryPredicates(name: String) throws {
        let ctx = makeContextFromSource("fun classify(c: Char): Boolean = c.\(name)()")
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "text", name].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }
}
