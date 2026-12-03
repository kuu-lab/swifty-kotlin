import Foundation

extension LeanParser {
    private static let declarationInvalidationEntry = featureSymbol(
        "kswiftk_lean_parser_declaration_invalidation", as: DeclarationInvalidationPlan.self
    )

    private typealias DeclarationInvalidationPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean declaration invalidation calculation. Input layout is documented in
    /// `DeclarationInvalidationFFI.lean`; output contains current declaration IDs.
    static func declarationInvalidation(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard let entry = declarationInvalidationEntry, !input.isEmpty, outputCapacity >= 0 else { return nil }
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
