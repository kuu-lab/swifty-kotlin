import Testing

@testable import CompilerCore

@Suite("Override default provider planner")
struct OverrideDefaultProviderPlannerTests {
    @Test("chain resolves to the nearest ancestor with a default")
    func chainResolution() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false, true],
            isOverride: [true, true, false],
            candidates: [[1], [2], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [2])
    }

    @Test("first candidate in declaration order wins the diamond")
    func diamondPriority() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, true, true],
            isOverride: [true, false, false],
            candidates: [[1, 2], [], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [1])
    }

    @Test("cycles terminate without a provider")
    func cyclesTerminate() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false],
            isOverride: [true, true],
            candidates: [[1], [0]]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [nil])
    }

    @Test("multiple roots map back to their own providers")
    func multipleRootsIndependentProviders() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [false, false, true, false, true],
            isOverride: [true, true, false, true, false],
            candidates: [[1], [2], [], [4], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0, 3, 1]) == [2, 4, 2])
    }

    @Test("root with its own default never resolves")
    func ownDefaultSkipsResolution() {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: [true, true],
            isOverride: [true, false],
            candidates: [[1], []]
        )
        #expect(LeanOverrideDefaultProviderPlanner.authoritativeResolve(graph: graph, roots: [0]) == [nil])
    }
}
