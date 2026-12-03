import Foundation

extension LeanParser {
    private typealias InnermostExprPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let innermostExprEntry = featureSymbol("kswiftk_lean_parser_innermost_expr", as: InnermostExprPlan.self)

    /// Runs the Lean innermost-expression scan.
    /// Input: `[count, start0, end0, id0, ..., offset]` triples + query.
    /// Returns the expression ID raw value, `.some(nil)` for no match.
    static func innermostExpr(_ input: [UInt64]) -> UInt64?? {
        guard let call = innermostExprEntry, input.count >= 2 else { return nil }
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
}

/// Public facade: `LeanParser` is internal to CompilerCore.
public enum LeanInnermostExpr {
    public static func scan(_ input: [UInt64]) -> UInt64?? {
        LeanParser.innermostExpr(input)
    }
}
