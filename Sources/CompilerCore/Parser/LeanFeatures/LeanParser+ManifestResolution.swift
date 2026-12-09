import Foundation

extension LeanParser {
    private static let manifestResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_manifest_resolution", as: WordPlan.self
    )

    static func resolveManifestAttributes(
        _ attributes: [(element: String, name: String, value: String)],
        package: String,
        applicationID: String
    ) -> [String]? {
        guard !attributes.isEmpty else { return [] }
        let originalValues = attributes.map(\.value)
        guard let values = substituteManifestApplicationID(originalValues, applicationID: applicationID) else {
            return nil
        }

        var input: [UInt64] = [1, UInt64(attributes.count)]
        appendManifestResolutionString(package, to: &input)
        var capacity = attributes.count * (package.utf8.count + 2)
        for (attribute, value) in zip(attributes, values) {
            appendManifestResolutionString(attribute.element, to: &input)
            appendManifestResolutionString(attribute.name, to: &input)
            appendManifestResolutionString(value, to: &input)
            // Swift's prefix and character searches use Unicode grapheme boundaries.
            input.append(value.hasPrefix(".") ? 1 : 0)
            input.append(value.contains(".") ? 1 : 0)
            capacity += value.utf8.count
        }
        return runManifestResolution(input, count: attributes.count, capacity: capacity)
    }

    private static func substituteManifestApplicationID(
        _ values: [String], applicationID: String
    ) -> [String]? {
        // Use Foundation's NSString matching, including matches within a Swift Character.
        let pieces = values.map { ($0 as NSString).components(separatedBy: "${applicationId}") }
        guard pieces.contains(where: { $0.count > 1 }) else { return values }

        var input: [UInt64] = [0, UInt64(pieces.count)]
        appendManifestResolutionString(applicationID, to: &input)
        var capacity = values.count
        for row in pieces {
            input.append(UInt64(row.count))
            capacity += (row.count - 1) * applicationID.utf8.count
            for piece in row {
                appendManifestResolutionString(piece, to: &input)
                capacity += piece.utf8.count
            }
        }
        return runManifestResolution(input, count: values.count, capacity: capacity)
    }

    private static func appendManifestResolutionString(_ value: String, to words: inout [UInt64]) {
        words.append(UInt64(value.utf8.count))
        words.append(contentsOf: value.utf8.lazy.map(UInt64.init))
    }

    private static func runManifestResolution(
        _ input: [UInt64], count: Int, capacity: Int
    ) -> [String]? {
        guard let entry = manifestResolutionEntry else { return nil }
        var output = [UInt64](repeating: 0, count: capacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written <= UInt64(output.count) else { return nil }
        var index = 0
        var values: [String] = []
        values.reserveCapacity(count)
        for _ in 0..<count {
            guard index < Int(written) else { return nil }
            let length = output[index]
            index += 1
            guard length <= written - UInt64(index) else { return nil }
            let end = index + Int(length)
            let words = output[index..<end]
            guard words.allSatisfy({ $0 <= UInt8.max }),
                  let value = String(bytes: words.lazy.map(UInt8.init), encoding: .utf8)
            else { return nil }
            values.append(value)
            index = end
        }
        return index == Int(written) ? values : nil
    }
}
