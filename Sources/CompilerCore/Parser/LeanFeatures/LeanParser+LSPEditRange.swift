import Foundation

extension LeanParser {
    private typealias LSPEditRangePlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let lspOverrideInsertionEntry = featureSymbol("kswiftk_lean_parser_lsp_override_insertion", as: LSPEditRangePlan.self)
    private static let lspConstRemovalEntry = featureSymbol("kswiftk_lean_parser_lsp_const_removal", as: LSPEditRangePlan.self)

    /// Runs the Lean override-insertion scan.
    /// Input: `[count, cls, flags, start, end, ...]` 4 words per token.
    /// Returns the insertion position, `.some(nil)` when no token matches.
    static func lspOverrideInsertion(_ input: [UInt64]) -> UInt64?? {
        guard let call = lspOverrideInsertionEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: 2)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        if output[0] == 0 { return .some(nil) }
        guard count == 2 else { return nil }
        return .some(output[1])
    }

    /// Runs the Lean const-removal scan.
    /// Returns `(start, end)` positions, `.some(nil)` when no removal applies.
    static func lspConstRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        guard let call = lspConstRemovalEntry, input.count >= 1 else { return nil }
        var output = Array(repeating: UInt64.max, count: 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 1, count <= output.count else { return nil }
        if output[0] == 0 { return .some(nil) }
        guard count == 3 else { return nil }
        return .some((output[1], output[2]))
    }
}

/// Public facade for LSPServer: `LeanParser` itself is internal to
/// CompilerCore, so the LSP edit-range scans are re-exported here.
public enum LeanLSPEditRange {
    public static func overrideInsertion(_ input: [UInt64]) -> UInt64?? {
        LeanParser.lspOverrideInsertion(input)
    }

    public static func constRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        LeanParser.lspConstRemoval(input)
    }
}
