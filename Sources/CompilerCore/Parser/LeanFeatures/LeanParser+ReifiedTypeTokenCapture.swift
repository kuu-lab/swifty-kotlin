import Foundation

extension LeanParser {
    private static let reifiedTypeTokenCaptureEntry = featureSymbol(
        "kswiftk_lean_parser_reified_type_token_capture", as: WordPlan.self
    )

    static func reifiedTypeTokenCapture(_ input: [UInt64], outputCapacity: Int) -> [SymbolID]? {
        guard let entry = reifiedTypeTokenCaptureEntry, input.count >= 2, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return output[0..<Int(count)].map {
            SymbolID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: $0)))
        }
    }
}
