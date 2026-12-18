@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ScopeCallablePropertyPriorityTests {
    @Test(arguments: [true, false])
    func aliasAndWildcardAgainstSamePackageFunction(useAlias: Bool) throws {
        let provider = """
        package provider
        class Holder
        val Holder.aliased: () -> String get() = { "alias" }
        val Holder.pick: () -> String get() = { "wildcard" }
        """
        let imports = useAlias
            ? "import provider.Holder\nimport provider.aliased as pick"
            : "import provider.*"
        let consumer = """
        package consumer
        \(imports)
        fun Holder.pick(): String = "same package"
        fun choose(): String = Holder().pick()
        """

        try withTemporaryFiles(contents: [provider, consumer]) { paths in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: paths, includeStdlib: false)
            try runToLowering(ctx)
            assertExpectedDiagnostics([], in: ctx)

            let symbols = try #require(ctx.sema?.symbols)
            let alias = try #require(symbols.lookup(fqName: ["provider", "aliased"].map(ctx.interner.intern)))
            let samePackage = try #require(symbols.lookup(fqName: ["consumer", "pick"].map(ctx.interner.intern)))
            let kir = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "choose", in: kir, interner: ctx.interner)
            let calls = body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      symbol == alias || symbol == samePackage else { return nil }
                return symbol
            }
            #expect(calls == [useAlias ? alias : samePackage])
        }
    }

}
