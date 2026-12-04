@testable import CompilerCore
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
        fun main() { println(Holder().pick()) }
        """

        try compileAndRunKotlinSources(
            [provider, consumer],
            expectedOutput: useAlias ? "alias\n" : "same package\n",
            moduleName: "CallableInvocationImportPriority",
            allowDefaultStdlibLibrary: true
        )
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
