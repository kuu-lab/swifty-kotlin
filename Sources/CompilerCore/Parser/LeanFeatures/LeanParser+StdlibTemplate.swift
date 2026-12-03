import Foundation

struct StdlibTemplatePlanLine {
    let role: Int
    let conditionMask: UInt64
    let keepsListed: Bool
}

extension LeanParser {
    private typealias StdlibTemplatePlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let stdlibTemplateEntry = featureSymbol("kswiftk_lean_parser_stdlib_template", as: StdlibTemplatePlan.self)

    /// Runs the Lean stdlib template scan.
    /// Returns `.some((line, reason))` on validation failure (line 0 = EOF),
    /// `.some(nil)`+plan lines via out parameter on success — encoded as:
    /// outer nil = unavailable, otherwise (errorLine, reason, lines).
    static func stdlibTemplateScan(_ input: [UInt64]) -> (errorLine: Int, reason: Int, lines: [StdlibTemplatePlanLine])?? {
        guard let call = stdlibTemplateEntry, input.count >= 1 else { return nil }
        let lineCount = Int(input[0])
        var output = Array(repeating: UInt64.max, count: 1 + 3 * lineCount + 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 3, count <= output.count else { return nil }
        if output[0] == 0 {
            return .some((errorLine: Int(output[1]), reason: Int(output[2]), lines: []))
        }
        guard count == 1 + 3 * lineCount else { return nil }
        var lines: [StdlibTemplatePlanLine] = []
        for i in 0 ..< lineCount {
            lines.append(StdlibTemplatePlanLine(
                role: Int(output[1 + 3 * i]),
                conditionMask: output[2 + 3 * i],
                keepsListed: output[3 + 3 * i] == 1
            ))
        }
        return .some((errorLine: -1, reason: 0, lines: lines))
    }
}
