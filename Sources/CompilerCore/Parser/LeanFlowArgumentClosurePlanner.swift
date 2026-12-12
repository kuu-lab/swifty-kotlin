import Foundation

enum LeanFlowArgumentClosurePlanner {
    /// Returns the dense nodes reachable by walking producer inputs and
    /// container writes backwards from the seeds. The Lean scan owns the
    /// reachability verdict; Swift only validates and serializes the graph.
    static func reachableNodes(nodeCount: Int, seeds: [Int], producerInputs: [[Int]], containerWrites: [[Int]]) -> [Int]? {
        guard nodeCount >= 0,
              producerInputs.count == nodeCount,
              containerWrites.count == nodeCount,
              seeds.allSatisfy({ $0 >= 0 && $0 < nodeCount }),
              producerInputs.allSatisfy({ row in
                  row.allSatisfy { $0 >= 0 && $0 < nodeCount }
              }),
              containerWrites.allSatisfy({ row in
                  row.allSatisfy { $0 >= 0 && $0 < nodeCount }
              })
        else { return nil }

        var words: [UInt64] = [UInt64(nodeCount), UInt64(seeds.count)]
        words.reserveCapacity(2 + seeds.count + producerInputs.reduce(0) { $0 + $1.count + 1 } + containerWrites.reduce(0) { $0 + $1.count + 1 })
        words.append(contentsOf: seeds.map(UInt64.init))
        for rows in [producerInputs, containerWrites] {
            for row in rows {
                words.append(UInt64(row.count))
                words.append(contentsOf: row.map(UInt64.init))
            }
        }

        guard let result = LeanParser.flowArgumentClosure(
            FlowArgumentClosureScanInput(values: words),
            capacityBoost: nodeCount + 1
        ), result.valid != 0 else { return nil }

        var previous = -1
        var nodes: [Int] = []
        nodes.reserveCapacity(result.nodes.count)
        for word in result.nodes {
            guard let node = Int(exactly: word), node >= 0, node < nodeCount, node > previous else {
                return nil
            }
            previous = node
            nodes.append(node)
        }
        return nodes
    }
}
