package enum LeanJVMAnnotationAttributePlan {
    package enum Entry {
        case annotation(Int)
        case metadata
        case invalidTypeParameterIndex
    }

    package struct Group {
        package let visible: Bool
        package let count: UInt16?
        package let entries: [Entry]
    }

    package static func word(visible: Bool, parameterIndex: Int = 0) -> UInt64 {
        (UInt64(parameterIndex) << 1) | (visible ? 1 : 0)
    }

    package static func groups(annotations: [UInt64], hasMetadata: Bool) -> [Group]? {
        guard let result = LeanParser.runScan(JVMAnnotationAttributePlanInput(
            annotations: annotations,
            hasMetadata: hasMetadata ? 1 : 0
        )) else { return nil }

        var offset = 0
        var groups: [Group] = []
        for (visible, countWord) in [(true, result.visibleCount), (false, result.invisibleCount)] {
            let count = UInt16(exactly: countWord)
            guard count != nil || countWord == UInt64.max else { return nil }
            let end = offset + Int(count ?? 0)
            guard end <= result.entries.count else { return nil }
            var entries: [Entry] = []
            entries.reserveCapacity(end - offset)
            for word in result.entries[offset ..< end] {
                switch word {
                case UInt64.max:
                    entries.append(.invalidTypeParameterIndex)
                case UInt64.max - 1:
                    entries.append(.metadata)
                default:
                    guard word < UInt64(annotations.count) else { return nil }
                    entries.append(.annotation(Int(word)))
                }
            }
            groups.append(Group(visible: visible, count: count, entries: entries))
            offset = end
        }
        return offset == result.entries.count ? groups : nil
    }
}
