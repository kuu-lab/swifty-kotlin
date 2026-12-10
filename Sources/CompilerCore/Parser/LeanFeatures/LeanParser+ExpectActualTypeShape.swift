extension LeanParser {
    private typealias ExpectActualTypeShapeMatcher = @convention(c) (
        UnsafePointer<UInt64>?, Int
    ) -> UInt8

    private static let expectActualTypeShapeEntry = featureSymbol(
        "kswiftk_lean_parser_match_expect_actual_type_shape", as: ExpectActualTypeShapeMatcher.self
    )

    static func matchExpectActualTypeShape(words: [UInt64]) -> Bool {
        guard let match = expectActualTypeShapeEntry else {
            preconditionFailure("Lean expect/actual type shape matching is unavailable")
        }
        let result = words.withUnsafeBufferPointer { buffer in
            match(buffer.baseAddress, buffer.count)
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean returned an invalid expect/actual type shape decision")
        }
    }
}
