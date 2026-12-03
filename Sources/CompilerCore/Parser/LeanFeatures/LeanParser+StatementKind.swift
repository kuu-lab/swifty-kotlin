import Foundation

extension LeanParser {
    private static let statementKindEntry = featureSymbol("kswiftk_lean_parser_statement_kind", as: StatementKindPlan.self)

    private typealias StatementKindPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean statement kind classification.
    /// Input words: `[leadClass, childCount, bits...]`; returns the encoded
    /// kind (0 statement, 1 ifExpr, 2 whenExpr, 3 tryExpr, 4 callExpr).
    static func statementKind(_ input: [UInt64]) -> UInt64? {
        guard let statementKindCall = statementKindEntry, input.count >= 2 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                statementKindCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count == 1, output[0] != UInt64.max, output[0] <= 4 else { return nil }
        return output[0]
    }
}
