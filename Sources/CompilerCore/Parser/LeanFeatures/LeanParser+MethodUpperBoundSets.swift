import Foundation

extension LeanParser {
    private typealias MethodUpperBoundSetsEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let methodUpperBoundSetsEntry = featureSymbol(
        "kswiftk_lean_parser_method_upper_bound_sets", as: MethodUpperBoundSetsEntry.self
    )

    static func methodUpperBoundSets(input: [UInt64]) -> Bool? {
        guard let entry = methodUpperBoundSetsEntry else { return nil }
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
