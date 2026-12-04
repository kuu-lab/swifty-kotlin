extension LeanParser {
    private static let typeSignatureEncodingEntry = featureSymbol(
        "kswiftk_lean_parser_type_signature_encoding", as: LeanBatchCall.EntryPoint.self
    )

    static func typeSignatureEncoding(_ input: [UInt64]) -> String? {
        var capacity = max(16, input.count)
        while true {
            switch LeanBatchCall.invoke(typeSignatureEncodingEntry, input: input, outputCapacity: capacity) {
            case let .success(output):
                return String(decoding: output.map(UInt8.init), as: UTF8.self)
            case .failure(.outputTooSmall):
                guard capacity <= Int.max / 2 else { return nil }
                capacity *= 2
            case .failure:
                return nil
            }
        }
    }
}
