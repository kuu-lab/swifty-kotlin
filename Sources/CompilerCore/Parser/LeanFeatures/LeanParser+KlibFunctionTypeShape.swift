import Foundation

extension LeanParser {
    private static let klibFunctionTypeShapeEntry = featureSymbol(
        "kswiftk_lean_parser_klib_function_type_shape", as: WordPlan.self
    )

    /// Parses a fully qualified `kotlin.FunctionN` or
    /// `kotlin.coroutines.SuspendFunctionN` classifier through the bundled Lean implementation.
    static func klibFunctionTypeShape(_ classifierName: String) -> (arity: Int, isSuspend: Bool)? {
        guard let plan = klibFunctionTypeShapeEntry else {
            preconditionFailure("Lean Klib function type shape parsing is unavailable")
        }
        let input = classifierName.utf16.map(UInt64.init)
        let inputStorage = input.isEmpty ? [0] : input
        var output = [UInt64](repeating: 0, count: 3)
        let written = inputStorage.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max else {
            preconditionFailure("Lean Klib function type shape parsing did not return a valid result")
        }
        switch (written, output[0], output[2]) {
        case (1, 0, _):
            return nil
        case (3, 1, 0):
            return (Int(output[1]), false)
        case (3, 1, 1):
            return (Int(output[1]), true)
        default:
            preconditionFailure("Lean Klib function type shape parsing returned an invalid shape")
        }
    }
}
