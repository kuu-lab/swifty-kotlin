extension LeanParser {
    private static let androidXMLAttributeOrderEntry = featureSymbol(
        "kswiftk_lean_parser_android_xml_attribute_order", as: WordPlan.self
    )

    static func androidXMLAttributeOrder(_ attributes: [(String, String)]) -> [(String, String)]? {
        guard attributes.count > 1 else { return attributes }
        guard let order = androidXMLAttributeOrderEntry else { return nil }

        let nameOrder = attributes.sorted { $0.0 < $1.0 }
        var input: [UInt64] = []
        for (name, _) in nameOrder {
            // Send one word per Swift Character so a combining mark can invalidate the xmlns prefix.
            // One character beyond android:name distinguishes an exact match from a longer name.
            let prefix = name.prefix(13)
            input.append(UInt64(prefix.count))
            input.append(contentsOf: prefix.lazy.map { UInt64($0.asciiValue ?? 0) })
        }
        var output = [UInt64](repeating: UInt64.max, count: attributes.count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return order(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written == output.count, output.allSatisfy({ $0 < nameOrder.count }) else { return nil }
        return output.map { nameOrder[Int($0)] }
    }
}
