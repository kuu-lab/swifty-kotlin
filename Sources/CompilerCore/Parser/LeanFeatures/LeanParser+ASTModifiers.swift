import Foundation

extension LeanParser {
    private static let astModifierPlanEntry = featureSymbol("kswiftk_lean_parser_ast_modifiers", as: ASTModifierPlan.self)

    private typealias ASTModifierPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    // Input: site followed by modifier codes. Output: up to two (token, diagnostic, partner) triples per modifier.
    static func astModifierPlan(_ input: [UInt64]) -> [UInt64]? {
        let occurrenceCount = input.count - 1
        guard let astModifierPlanCall = astModifierPlanEntry, occurrenceCount > 0, occurrenceCount <= Int.max / 6 else { return nil }
        var output = Array(repeating: UInt64.max, count: occurrenceCount * 6)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                astModifierPlanCall(
                    inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count
                )
            }
        }
        guard count <= UInt64(output.count), count.isMultiple(of: 3) else { return nil }
        return Array(output.prefix(Int(count)))
    }
}
