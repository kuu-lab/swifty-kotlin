import Foundation

extension LeanParser {
    private static let nativeAssignmentTargetsEntry = featureSymbol(
        "kswiftk_lean_parser_native_assignment_targets", as: WordPlan.self
    )

    static func nativeAssignmentTargets(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let entry = nativeAssignmentTargetsEntry,
              !input.isEmpty,
              outputCapacity >= 0
        else { return nil }

        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return Array(output[..<Int(count)])
    }
}
