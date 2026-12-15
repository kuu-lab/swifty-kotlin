#if canImport(Testing)
@testable import CompilerCore
import Testing

extension MavenDependencyResolverTests {
    @Test
    func traversalLoadsEachModuleOnceAndPreservesRequestArrivalOrder() throws {
        let failed = MavenModuleID(group: "g", artifact: "failed")
        let producer = MavenModuleID(group: "g", artifact: "producer")
        let known = MavenModuleID(group: "g", artifact: "known")
        let later = MavenModuleID(group: "g", artifact: "later")
        let shared = MavenModuleID(group: "g", artifact: "shared")
        let constraintOnly = MavenModuleID(group: "g", artifact: "constraint-only")
        let excluded = MavenModuleID(group: "org.jetbrains.kotlin", artifact: "kotlin-stdlib")

        func edge(_ module: MavenModuleID, _ version: String, strict: Bool = false) -> MavenDependencyResolver.Dependency {
            .init(module: module, version: version, strict: strict)
        }

        func spellings(_ requests: MavenDependencyResolver.Requests) -> [String] {
            requests.entries.map { $0.version + ($0.strict ? "!" : "") }
        }

        var loaded: [MavenModuleID] = []
        var requestsAtLoad: [MavenModuleID: [String]] = [:]
        let roots: [MavenCoordinate] = [
            .init(module: failed, version: "1"),
            .init(module: producer, version: "1"),
            .init(module: known, version: "1"),
            .init(module: producer, version: "2"),
            .init(module: excluded, version: "1"),
        ]
        let result = try #require(LeanParser.mavenDependencyTraversal(
            roots: roots, excluded: MavenDependencyResolver.excludedModules
        ) { module, requests in
            loaded.append(module)
            requestsAtLoad[module] = spellings(requests)
            switch module {
            case producer:
                return (
                    [
                        edge(later, "01", strict: true), edge(later, "001"), edge(known, "2"),
                        edge(constraintOnly, "9"), edge(excluded, "2"),
                    ],
                    [edge(later, "1"), edge(shared, "1"), edge(later, "2", strict: true), edge(failed, "2")]
                )
            case known:
                return ([edge(later, "03")], [edge(excluded, "3")])
            case later:
                return ([edge(known, "3")], [edge(shared, "2")])
            case shared:
                return ([], [edge(producer, "3")])
            default:
                return nil
            }
        })

        let expectedOrder = [failed, producer, known, later, shared]
        #expect(loaded == expectedOrder)
        #expect(result.order == expectedOrder)
        #expect(requestsAtLoad == [
            failed: ["1"], producer: ["1", "2"], known: ["1", "2"],
            later: ["1", "01", "001", "2!", "03"], shared: ["1", "2"],
        ])
        #expect(result.requests.mapValues(spellings) == [
            failed: ["1", "2"], producer: ["1", "2", "3"], known: ["1", "2", "3"],
            later: ["1", "01", "001", "2!", "03"], shared: ["1", "2"],
        ])
    }
}
#endif
