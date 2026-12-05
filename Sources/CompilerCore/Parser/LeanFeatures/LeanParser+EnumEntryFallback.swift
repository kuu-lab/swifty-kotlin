extension LeanParser {
    static func enumEntryFallbackRanges(_ tokens: [Token]) -> [Range<Int>]? {
        let codes = tokens.map { UInt8(declarationDispatchTokenCode($0.kind).rawValue) }
        guard let result = runScan(EnumEntryFallbackInput(tokens: codes), capacityBoost: tokens.count),
              result.ranges.count.isMultiple(of: 2)
        else {
            return nil
        }

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(result.ranges.count / 2)
        var previousEnd = 0
        for offset in stride(from: 0, to: result.ranges.count, by: 2) {
            guard let start = Int(exactly: result.ranges[offset]),
                  let end = Int(exactly: result.ranges[offset + 1]),
                  previousEnd < start, start < end, end <= tokens.count
            else {
                return nil
            }
            ranges.append(start ..< end)
            previousEnd = end
        }
        return ranges
    }
}
