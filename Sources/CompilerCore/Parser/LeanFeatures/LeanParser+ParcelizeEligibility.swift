extension LeanParser {
    private static func appendParcelizeEligibilityU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendParcelizeEligibilityString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendParcelizeEligibilityU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Evaluates Parcelize eligibility from a direct-supertype graph.
    /// Nodes contain dot-separated fully qualified names, simple names, and edge target indices.
    static func parcelizeEligibility(
        isClass: Bool,
        isInner: Bool,
        originBits: UInt64,
        nodes: [(fqName: String, simpleName: String, edges: [UInt64])]
    ) -> UInt64? {
        var input: [UInt8] = []
        appendParcelizeEligibilityU64(&input, isClass ? 1 : 0)
        appendParcelizeEligibilityU64(&input, isInner ? 1 : 0)
        appendParcelizeEligibilityU64(&input, originBits)
        appendParcelizeEligibilityU64(&input, UInt64(nodes.count))
        for node in nodes {
            appendParcelizeEligibilityString(&input, node.fqName)
            appendParcelizeEligibilityString(&input, node.simpleName)
            appendParcelizeEligibilityU64(&input, UInt64(node.edges.count))
            for edge in node.edges {
                appendParcelizeEligibilityU64(&input, edge)
            }
        }
        guard let result = runScan(ParcelizeEligibilityInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        return result.words[0]
    }
}
