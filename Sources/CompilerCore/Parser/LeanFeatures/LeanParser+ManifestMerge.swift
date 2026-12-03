import Foundation

extension LeanParser {
    private typealias ManifestMergePlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let manifestMergeEntry = featureSymbol("kswiftk_lean_parser_manifest_merge", as: ManifestMergePlan.self)

    /// Runs the Lean manifest merge. Input per the FFI layout; returns the
    /// merged tree words (pre-order encoding) or nil when unavailable.
    static func manifestMerge(_ input: [UInt64]) -> [UInt64]? {
        guard let call = manifestMergeEntry, input.count >= 8 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count * 2 + 64)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 4, count <= output.count, count != UInt64.max else { return nil }
        return Array(output[0 ..< Int(count)])
    }
}
