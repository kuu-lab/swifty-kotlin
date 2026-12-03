import Foundation

extension LeanParser {
    private static let topLevelFunctionReachabilityEntry = featureSymbol(
        "kswiftk_lean_parser_top_level_function_reachability", as: TopLevelFunctionReachabilityPlan.self
    )

    private typealias TopLevelFunctionReachabilityPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean top-level function reachability calculation. Input layout is
    /// documented in `TopLevelFunctionReachabilityFFI.lean`; output contains omitted
    /// candidate positions in the caller's candidate array.
    static func topLevelFunctionReachability(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard let entry = topLevelFunctionReachabilityEntry, !input.isEmpty, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return output[0..<Int(count)].map { Int($0) }
    }
}
