import Foundation

extension LeanParser {
    private static let mavenRequestsEntry = featureSymbol(
        "kswiftk_lean_parser_maven_requests", as: MavenRequestsPlan.self
    )

    private typealias MavenRequestsPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean Maven request aggregation. Input layout is documented in
    /// `MavenRequestsFFI.lean`; output is one arrival-order request position.
    static func mavenRequestSelection(_ input: [UInt64]) -> Int? {
        guard let entry = mavenRequestsEntry, !input.isEmpty else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1, output[0] <= UInt64(Int.max) else { return nil }
        return Int(output[0])
    }
}
