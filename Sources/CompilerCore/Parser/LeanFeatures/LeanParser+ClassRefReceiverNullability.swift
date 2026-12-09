extension LeanParser {
    private static let classRefReceiverNullabilityEntry = featureSymbol(
        "kswiftk_lean_parser_class_ref_receiver_nullability", as: WordPlan.self
    )

    static func classRefReceiverCanBeNull(_ input: [UInt64]) -> Bool? {
        guard let plan = classRefReceiverNullabilityEntry, !input.isEmpty else { return nil }
        var output: UInt64 = 0
        let count = input.withUnsafeBufferPointer {
            plan($0.baseAddress!, $0.count, &output, 1)
        }
        guard count == 1, output <= 1 else { return nil }
        return output == 1
    }
}
