import Testing

@testable import CompilerCore

@Suite("Override default provider planner")
struct OverrideDefaultProviderPlannerTests {
    private func parity(
        hasDefault: [Bool], isOverride: [Bool], candidates: [[Int]], roots: [Int], fileID: String = ""
    ) {
        let graph = LeanOverrideDefaultProviderPlanner.Graph(
            hasDefault: hasDefault, isOverride: isOverride, candidates: candidates
        )
        let lean = LeanOverrideDefaultProviderPlanner.resolve(graph: graph, roots: roots)
        let fallback = LeanOverrideDefaultProviderPlanner.fallbackResolve(graph: graph, roots: roots)
        #expect(lean == fallback)
    }

    @Test("Lean resolution matches legacy fallback across small graphs")
    func leanResolutionMatchesLegacyFallback() {
        var seed: UInt64 = 0x12345678
        func nextRandom(_ bound: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(bound))
        }
        for nodeCount in 1 ... 4 {
            for _ in 0 ..< 120 {
                let hasDefault = (0 ..< nodeCount).map { _ in nextRandom(2) == 1 }
                let isOverride = (0 ..< nodeCount).map { _ in nextRandom(2) == 1 }
                let candidates: [[Int]] = (0 ..< nodeCount).map { _ in
                    let length = nextRandom(nodeCount + 1)
                    return (0 ..< length).map { _ in nextRandom(nodeCount) }
                }
                let roots = [nextRandom(nodeCount)]
                parity(hasDefault: hasDefault, isOverride: isOverride, candidates: candidates, roots: roots)
            }
        }
    }

    @Test("chain resolves to the nearest ancestor with a default")
    func chainResolution() {
        parity(
            hasDefault: [false, false, true],
            isOverride: [true, true, false],
            candidates: [[1], [2], []],
            roots: [0]
        )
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
