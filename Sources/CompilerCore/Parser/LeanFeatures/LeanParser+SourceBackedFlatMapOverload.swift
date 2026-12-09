import Foundation

extension LeanParser {
    private typealias SourceBackedFlatMapOverloadPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let sourceBackedFlatMapOverloadEntry = featureSymbol(
        "kswiftk_lean_parser_source_backed_flat_map_overload",
        as: SourceBackedFlatMapOverloadPlan.self
    )

    static func sourceBackedFlatMapOverload(_ input: [UInt64]) -> UInt64? {
        guard let entry = sourceBackedFlatMapOverloadEntry, input.count >= 3 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return output[0]
    }
}
