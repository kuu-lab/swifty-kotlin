package enum LeanNativeObjectPartitionPlanner {
    package static func plan(weights: [Int], workerCount: Int, maxWeightPerPartition: Int) -> [[Int]]? {
        let input = NativeObjectPartitionPlanInput(
            weights: weights.map { UInt64(bitPattern: Int64($0)) },
            workers: UInt64(bitPattern: Int64(workerCount)),
            budget: UInt64(bitPattern: Int64(maxWeightPerPartition))
        )
        guard let words = LeanParser.runScan(input, capacityBoost: weights.count)?.partitions else { return nil }
        guard !weights.isEmpty, workerCount > 0 else { return words.isEmpty ? [] : nil }

        var cursor = 0
        var remaining = weights.count
        var seen = Array(repeating: false, count: weights.count)
        var partitions: [[Int]] = []
        while cursor < words.count {
            guard let length = Int(exactly: words[cursor]), length > 0,
                  length < words.count - cursor, length <= remaining
            else { return nil }
            cursor += 1
            let end = cursor + length
            var partition: [Int] = []
            partition.reserveCapacity(length)
            for word in words[cursor ..< end] {
                guard let index = Int(exactly: word), index < weights.count, !seen[index] else { return nil }
                seen[index] = true
                partition.append(index)
            }
            partitions.append(partition)
            remaining -= length
            cursor = end
        }
        return remaining == 0 ? partitions : nil
    }
}
