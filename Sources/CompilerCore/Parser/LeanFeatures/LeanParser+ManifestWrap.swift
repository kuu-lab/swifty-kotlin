import Foundation

extension LeanParser {
    private typealias ManifestWrapPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let manifestWrapEntry = featureSymbol("kswiftk_lean_parser_manifest_wrap", as: ManifestWrapPlan.self)

    /// Runs the Lean manifest wrapping.
    /// Input: `[count, bytes..., hasMain]`; returns the manifest bytes.
    static func manifestWrap(_ input: [UInt64]) -> [UInt64]? {
        guard let call = manifestWrapEntry, input.count >= 2 else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count * 2 + 64)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        let length = Int(output[0])
        guard count == 1 + length else { return nil }
        return Array(output[1 ..< 1 + length])
    }
}

/// Public facade for CompilerBackend: `LeanParser` is internal to CompilerCore.
public enum LeanManifestWrap {
    public static func wrap(_ input: [UInt64]) -> [UInt64]? {
        LeanParser.manifestWrap(input)
    }
}
