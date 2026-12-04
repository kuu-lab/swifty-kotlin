import Foundation

struct ExplicitTypeArgsScanOutcome {
    let consumed: Int
    let typePositions: [Int]
}

extension LeanParser {
    private static let explicitTypeArgsScanEntry = featureSymbol("kswiftk_lean_parser_explicit_type_args_scan", as: ExplicitTypeArgsScanPlan.self)

    private typealias ExplicitTypeArgsScanPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean explicit type-arguments scan.
    /// Input: `[count, class0, width0, ...]` interleaved.
    static func explicitTypeArgsScan(_ input: [UInt64]) -> ExplicitTypeArgsScanOutcome?? {
        guard let call = explicitTypeArgsScanEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count + 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        if output[0] == 0 { return .some(nil) }
        let typeCount = Int(output[2])
        guard count == 3 + typeCount else { return nil }
        let positions = (0 ..< typeCount).map { Int(output[3 + $0]) }
        return .some(ExplicitTypeArgsScanOutcome(consumed: Int(output[1]), typePositions: positions))
    }
}
