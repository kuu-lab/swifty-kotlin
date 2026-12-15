package func linuxMappedPathsWithLean(_ maps: String) -> [String]? {
    let bytes = Array(maps.utf8)
    // A range uses two words per record, which needs at least twelve bytes including its newline.
    let rangeWordCapacity = bytes.count / 6 + 2
    guard let result = LeanParser.runScan(
        LinuxMappedPathsInput(bytes: bytes),
        capacityBoost: rangeWordCapacity
    ), result.words.count.isMultiple(of: 2) else {
        return nil
    }

    let words = result.words
    var paths: [String] = []
    paths.reserveCapacity(words.count / 2)
    for index in stride(from: 0, to: words.count, by: 2) {
        let start = words[index]
        let end = words[index + 1]
        guard start < end, end <= UInt64(bytes.count) else { return nil }
        paths.append(String(decoding: bytes[Int(start) ..< Int(end)], as: UTF8.self))
    }
    return paths
}
