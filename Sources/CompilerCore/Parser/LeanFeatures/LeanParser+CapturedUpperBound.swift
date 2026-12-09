extension LeanParser {
    private typealias CapturedUpperBoundEntry = @convention(c) (UnsafePointer<UInt8>?, Int, UInt8) -> UInt8

    private static let capturedUpperBoundEntry = featureSymbol(
        "kswiftk_lean_parser_captured_upper_bound",
        as: CapturedUpperBoundEntry.self
    )

    static func capturedUpperBoundApproximation(_ input: [UInt8], position: UInt8) -> Bool? {
        guard let call = capturedUpperBoundEntry else { return nil }
        return input.withUnsafeBufferPointer { buffer in
            switch call(buffer.baseAddress, buffer.count, position) {
            case 0: false
            case 1: true
            default: nil
            }
        }
    }
}
