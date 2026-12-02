import Foundation

extension LeanParser {
    private static let roundTripJVMMethodInputEntry = featureSymbol("kswiftk_lean_parser_jvm_method_input", as: RoundTripJVMMethodInput.self)

    private typealias RoundTripJVMMethodInput = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> Int

    static func roundTripJVMMethodInput(_ input: [UInt64], outputCount: Int) -> [UInt64]? {
        guard let roundTripJVMMethodInputCall = roundTripJVMMethodInputEntry, !input.isEmpty, outputCount > 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: outputCount)
        let count = input.withUnsafeBufferPointer { words in
            output.withUnsafeMutableBufferPointer { result in
                roundTripJVMMethodInputCall(words.baseAddress!, words.count, result.baseAddress!, result.count)
            }
        }
        return count == outputCount ? output : nil
    }
}
