import Foundation

/// Opt-in evidence from the actual planned Native object buckets. Costs use
/// the Lean planner's positiveCost definition (max 1 instruction).
struct NativeObjectPartitionPlanReceipt {
    let totalCost: UInt64?
    let maxFunctionCost: UInt64
    let minBucketCost: UInt64?
    let maxBucketCost: UInt64?
    let overBudgetBuckets: Int

    static func measure(
        partitions: [[Int]], instructionBudget: Int, weightAt: (Int) -> Int
    ) -> Self {
        // Unrepresentable aggregate sums are reported as overflow rather than
        // trapping or changing the compilation. The planner uses unbounded Nat.
        func add(_ sum: UInt64?, _ cost: UInt64) -> UInt64? {
            guard let sum else { return nil }
            let (value, overflow) = sum.addingReportingOverflow(cost)
            return overflow ? nil : value
        }

        let budget = UInt64(max(1, instructionBudget))
        var total: UInt64? = 0
        var largestFunction: UInt64 = 0
        var smallestBucket: UInt64?
        var largestBucket: UInt64? = 0
        var overBudget = 0
        for partition in partitions {
            var cost: UInt64? = 0
            for index in partition {
                let weight = UInt64(max(1, weightAt(index)))
                total = add(total, weight)
                cost = add(cost, weight)
                largestFunction = max(largestFunction, weight)
            }
            if let cost {
                smallestBucket = min(smallestBucket ?? cost, cost)
                if let largest = largestBucket { largestBucket = max(largest, cost) }
                if cost > budget { overBudget += 1 }
            } else {
                largestBucket = nil
                overBudget += 1
            }
        }
        return Self(
            totalCost: total, maxFunctionCost: largestFunction,
            minBucketCost: partitions.isEmpty ? 0 : smallestBucket,
            maxBucketCost: largestBucket, overBudgetBuckets: overBudget
        )
    }

    private static func escapedTarget(_ target: String) -> String {
        target.addingPercentEncoding(withAllowedCharacters: CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.+"
        )) ?? "unknown"
    }

    /// bodyPartitions includes both normal and startup buckets. The startup
    /// subset uses O0; optimizedPartitions counts the remaining buckets (which
    /// also use O0 when the requested optimization level is O0). bodyWorkers
    /// describes the logical body worker slots, not the separate primary task.
    func line(
        target: String, opt: Int, schedule: String, bodyWorkers: Int, functions: Int,
        instructionBudget: Int, bodyPartitions: Int, startupPartitions: Int
    ) -> String {
        func cost(_ value: UInt64?) -> String { value.map(String.init) ?? "overflow" }
        return [
            "kswiftk-native-partition-plan", "mode=partitioned",
            "target=\(Self.escapedTarget(target))", "opt=\(opt)", "schedule=\(schedule)",
            "bodyWorkers=\(bodyWorkers)", "functions=\(functions)", "primaryObjects=1",
            "bodyPartitions=\(bodyPartitions)", "startupPartitions=\(startupPartitions)",
            "optimizedPartitions=\(bodyPartitions - startupPartitions)",
            "instructionBudget=\(instructionBudget)", "totalCost=\(cost(totalCost))",
            "maxFunctionCost=\(maxFunctionCost)", "minBucketCost=\(cost(minBucketCost))",
            "maxBucketCost=\(cost(maxBucketCost))", "overBudgetBuckets=\(overBudgetBuckets)",
        ].joined(separator: "\t")
    }

    static func unavailableLine(target: String, opt: Int, reason: String) -> String {
        "kswiftk-native-partition-plan\tmode=unpartitioned\ttarget=\(escapedTarget(target))\topt=\(opt)\treason=\(reason)"
    }

    static func write(_ line: String) {
        // Observability must not fail a compilation merely because its stderr
        // sink is unavailable. The report is independent of artifact contents.
        try? FileHandle.standardError.write(contentsOf: Data((line + "\n").utf8))
    }
}
