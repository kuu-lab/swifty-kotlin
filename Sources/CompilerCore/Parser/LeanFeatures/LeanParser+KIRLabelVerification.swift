import Foundation

extension LeanParser {
    private static let verifyKIRLabelsEntry = featureSymbol("kswiftk_lean_parser_kir_label_verify", as: WordPlan.self)

    static func kirLabelFailureIndices(_ input: [UInt64], limit: Int, bodyCount: Int) -> [Int]? {
        guard input.count >= 2, limit > 0, let verifyKIRLabelsCall = verifyKIRLabelsEntry else { return nil }
        var output = Array(repeating: UInt64.max, count: limit)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                verifyKIRLabelsCall(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        var indices: [Int] = []
        for rawIndex in output.prefix(Int(count)) {
            guard let index = Int(exactly: rawIndex), index > (indices.last ?? -1), index < bodyCount else {
                return nil
            }
            indices.append(index)
        }
        return indices
    }
}
