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

    @Test
    func scopePriorityStopsBeforeUnneededQueries() {
        var queries: [LeanParser.CallableInvocationScopeQuery] = []
        let local = LeanParser.callableInvocationScopePriority(isLocal: true) { query, _ in
            queries.append(query)
            return 0
        }
        #expect(local == 1)
        #expect(queries.isEmpty)

        let member = LeanParser.callableInvocationScopePriority(isLocal: false) { query, _ in
            queries.append(query)
            return query == .hasNominalOwner ? 1 : 0
        }
        #expect(member == 0)
        #expect(queries == [.hasNominalOwner, .isMemberExtension])

        queries.removeAll()
        var importIndices: [Int] = []
        let namedImport = LeanParser.callableInvocationScopePriority(isLocal: false) { query, index in
            queries.append(query)
            switch query {
            case .importCount:
                return 4
            case .namedImport:
                importIndices.append(index)
                return (index == 0 ? LeanParser.NamedCallableImport.differentAlias : .matchingAlias).rawValue
            default:
                return 0
            }
        }
        #expect(namedImport == 2)
        #expect(queries == [.hasNominalOwner, .importCount, .namedImport, .namedImport])
        #expect(importIndices == [0, 1])
    }
}
