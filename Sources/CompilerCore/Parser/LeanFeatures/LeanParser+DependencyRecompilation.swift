import Foundation

extension LeanParser {
    private static let dependencyRecompilationEntry = featureSymbol(
        "kswiftk_lean_parser_dependency_recompilation", as: DependencyRecompilationPlan.self
    )

    private typealias DependencyRecompilationPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean dependency-graph closure. The input layout is documented in
    /// `DependencyRecompilationFFI.lean`; output positions index the caller's `allFiles` order.
    static func dependencyRecompilation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard let entry = dependencyRecompilationEntry, !input.isEmpty, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        let writtenCount = Int(count)
        return output[0..<writtenCount].map { Int($0) }
    }
}
