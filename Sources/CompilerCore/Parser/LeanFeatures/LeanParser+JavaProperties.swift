import Foundation

extension LeanParser {
    static func javaProperties(_ text: String) throws -> [(key: String, value: String)] {
        let input = text.utf16.map(UInt64.init)
        guard input.count <= (Int.max - 4) / 3 else { throw javaPropertiesUnavailable }
        guard let result = runScan(
            JavaPropertiesInput(units: input),
            capacityBoost: input.count * 3 + 4
        ) else { throw javaPropertiesUnavailable }
        let words = result.words
        guard let status = words.first else { throw javaPropertiesUnavailable }
        if status == 1 {
            throw KlibFormatError.invalidManifest("malformed Unicode escape")
        }
        guard status == 0, words.count >= 2 else { throw javaPropertiesUnavailable }
        let pairCount = Int(words[1])
        var pairs: [(key: String, value: String)] = []
        pairs.reserveCapacity(pairCount)
        var position = 2

        func readUnits() throws -> [UInt16] {
            guard position < words.count else { throw javaPropertiesUnavailable }
            let count = Int(words[position])
            position += 1
            guard count <= words.count - position else { throw javaPropertiesUnavailable }
            let slice = words[position ..< position + count]
            position += count
            return try slice.map { word in
                guard let unit = UInt16(exactly: word) else { throw javaPropertiesUnavailable }
                return unit
            }
        }

        for _ in 0 ..< pairCount {
            let keyUnits = try readUnits()
            let valueUnits = try readUnits()
            pairs.append((
                key: String(decoding: keyUnits, as: UTF16.self),
                value: String(decoding: valueUnits, as: UTF16.self)
            ))
        }
        guard position == words.count else { throw javaPropertiesUnavailable }
        return pairs
    }

    private static var javaPropertiesUnavailable: KlibFormatError {
        .unreadableContainer("Unable to run the bundled Lean Java Properties parser. Build it with Scripts/build_lean.sh.")
    }
}
