extension LeanParser {
    enum CollectionFallbackElement {
        case element(TypeID)
        case entry(key: TypeID, value: TypeID)
    }

    private typealias ComputeCollectionFallbackElement = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let collectionFallbackElementEntry = featureSymbol(
        "kswiftk_lean_parser_collection_fallback_element", as: ComputeCollectionFallbackElement.self
    )

    static func collectionFallbackElement(_ words: [UInt64]) -> CollectionFallbackElement {
        guard let entry = collectionFallbackElementEntry else {
            preconditionFailure("Lean collection fallback element binding is unavailable")
        }
        var result: [UInt64] = [0, 0]
        let count = words.withUnsafeBufferPointer { input in
            result.withUnsafeMutableBufferPointer { output in
                entry(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        guard let first = UInt32(exactly: result[0]) else {
            preconditionFailure("Lean collection fallback returned an invalid TypeID")
        }
        let type = TypeID(rawValue: Int32(bitPattern: first))
        switch count {
        case 1:
            return .element(type)
        case 2:
            guard let second = UInt32(exactly: result[1]) else {
                preconditionFailure("Lean collection fallback returned an invalid Map.Entry value TypeID")
            }
            return .entry(key: type, value: TypeID(rawValue: Int32(bitPattern: second)))
        default:
            preconditionFailure("Lean collection fallback element binding failed")
        }
    }
}
