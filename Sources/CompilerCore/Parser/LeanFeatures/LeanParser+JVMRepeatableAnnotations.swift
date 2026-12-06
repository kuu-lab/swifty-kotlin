extension LeanParser {
    enum RepeatableContainerDecision: UInt8 {
        case missingContainer = 0
        case explicitContainerConflict = 1
        case useContainer = 2
    }

    static func jvmRepeatableAnnotationGroups(_ descriptors: [UInt64]) -> [[Int]]? {
        guard let result = runScan(
            JVMRepeatableAnnotationGroupsInput(descriptors: descriptors),
            capacityBoost: descriptors.count
        ) else { return nil }

        var groups: [[Int]] = []
        var offset = 0
        var remaining = descriptors.count
        while offset < result.words.count {
            guard let count = Int(exactly: result.words[offset]),
                  count > 0, count <= remaining, count < result.words.count - offset
            else { return nil }
            offset += 1
            let indices = result.words[offset ..< offset + count]
            guard indices.allSatisfy({ $0 < UInt64(descriptors.count) }) else { return nil }
            groups.append(indices.map(Int.init))
            offset += count
            remaining -= count
        }
        return remaining == 0 ? groups : nil
    }

    static func jvmRepeatableContainerDecision(
        hasContainer: Bool,
        hasExplicitContainer: Bool
    ) -> RepeatableContainerDecision? {
        let input = RepeatableContainerDecisionInput(
            hasContainer: hasContainer ? 1 : 0,
            hasExplicitContainer: hasExplicitContainer ? 1 : 0
        )
        guard let result = bindings?.scalars.repeatableContainerDecision.call(input) else { return nil }
        return RepeatableContainerDecision(rawValue: result.decision)
    }
}
