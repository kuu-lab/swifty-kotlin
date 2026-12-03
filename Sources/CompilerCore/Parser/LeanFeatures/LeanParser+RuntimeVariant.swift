import Foundation

extension LeanParser {
    private static let runtimeVariantEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_variant", as: RuntimeVariantPlan.self
    )

    private typealias RuntimeVariantPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs Lean Gradle runtime variant selection. Output is `[0, 0]` for no
    /// eligible candidate or `[1, position]` for the selected input position.
    static func runtimeVariantSelection(_ input: [UInt64]) -> (found: Bool, position: Int)? {
        guard let entry = runtimeVariantEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max, UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 2, output[0] <= 1, output[1] <= UInt64(Int.max) else { return nil }
        return (output[0] == 1, Int(output[1]))
    }
}
