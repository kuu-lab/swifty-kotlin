import Foundation

extension LeanParser {
    private typealias MaxStackRequirement = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let maxStackRequirementEntry = featureSymbol(
        "kswiftk_lean_parser_max_stack_requirement", as: MaxStackRequirement.self
    )

    static func maxStackRequirement(base: Int, widths: [Int]) -> Int? {
        guard let compute = maxStackRequirementEntry else { return nil }
        var input: [UInt64] = [UInt64(base), UInt64(widths.count)]
        for width in widths { input.append(UInt64(width)) }
        var output: [UInt64] = [0]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                compute(inputBuffer.baseAddress, inputBuffer.count, outputBuffer.baseAddress, 1)
            }
        }
        guard written == 1 else { return nil }
        return Int(output[0])
    }
}
