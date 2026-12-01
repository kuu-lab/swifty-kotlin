import Foundation

enum LeanOverrideDefaultProviderPlanner {
    struct Graph {
        var hasDefault: [Bool]
        var isOverride: [Bool]
        var candidates: [[Int]]
    }

    static func resolve(graph: Graph, roots: [Int]) -> [Int?]? {
        var input: [UInt64] = [UInt64(graph.hasDefault.count), UInt64(roots.count)]
        input.append(contentsOf: roots.map { UInt64($0) })
        for node in 0 ..< graph.hasDefault.count {
            var flags: UInt64 = 0
            if graph.hasDefault[node] { flags |= 1 }
            if graph.isOverride[node] { flags |= 2 }
            input.append(flags)
            input.append(UInt64(graph.candidates[node].count))
            input.append(contentsOf: graph.candidates[node].map { UInt64($0) })
        }
        guard let output = LeanParser.overrideDefaultProvider(input, rootCount: roots.count),
              output.count == roots.count
        else { return nil }
        return output.map { $0 == UInt64.max ? nil : Int($0) }
    }

    private static func fallbackScan(
        graph: Graph, inProgress: Set<Int>, fuel: Int, candidates: [Int]
    ) -> Int? {
        guard fuel > 0 else { return nil }
        for candidate in candidates {
            if graph.hasDefault[candidate] {
                return candidate
            }
            if graph.isOverride[candidate], !inProgress.contains(candidate) {
                if let hit = fallbackScan(
                    graph: graph,
                    inProgress: inProgress.union([candidate]),
                    fuel: fuel - 1,
                    candidates: graph.candidates[candidate]
                ) {
                    return hit
                }
            }
        }
        return nil
    }

    static func fallbackResolve(graph: Graph, roots: [Int]) -> [Int?] {
        roots.map { root in
            if graph.hasDefault[root] {
                return nil
            }
            return fallbackScan(
                graph: graph,
                inProgress: [root],
                fuel: graph.hasDefault.count + 1,
                candidates: graph.candidates[root]
            )
        }
    }

    static func authoritativeResolve(graph: Graph, roots: [Int]) -> [Int?] {
        resolve(graph: graph, roots: roots) ?? fallbackResolve(graph: graph, roots: roots)
    }
}
