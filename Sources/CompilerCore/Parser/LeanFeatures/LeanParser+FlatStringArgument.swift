import Foundation

extension LeanParser {
    private typealias FlatStringArgumentPlan = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let flatStringArgumentEntry = featureSymbol(
        "kswiftk_lean_parser_flat_string_argument", as: FlatStringArgumentPlan.self
    )

    static func flatStringArgumentPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let compute = flatStringArgumentEntry else { return nil }
        var output = [UInt64](repeating: 0, count: outputCapacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                compute(inputBuffer.baseAddress, inputBuffer.count, outputBuffer.baseAddress, outputCapacity)
            }
        }
        guard written != UInt64.max, written <= UInt64(outputCapacity) else { return nil }
        return Array(output.prefix(Int(written)))
    }
}
