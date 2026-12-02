import Foundation

extension LeanParser {
    private typealias FunctionSubtypeEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let functionSubtypeEntry = featureSymbol(
        "kswiftk_lean_parser_function_subtype", as: FunctionSubtypeEntry.self
    )

    static func functionSubtype(input: [UInt64]) -> Bool? {
        guard let entry = functionSubtypeEntry else { return nil }
        var input = input
        var output: UInt64 = 0
        let written = input.withUnsafeBufferPointer { inBuf in
            withUnsafeMutablePointer(to: &output) { outPtr in
                entry(inBuf.baseAddress, input.count, outPtr, 1)
            }
        }
        guard written == 1 else { return nil }
        return output == 1
    }
}
