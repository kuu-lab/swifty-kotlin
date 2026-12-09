import Foundation

struct StdlibTemplatePlanLine {
    let role: Int
    let conditionMask: UInt64
    let keepsListed: Bool
}

extension LeanParser {
    static func stdlibTemplateScan(_ input: [UInt64]) -> (errorLine: Int, reason: Int, lines: [StdlibTemplatePlanLine])?? {
        guard input.count >= 1 else { return nil }
        let lineCount = Int(input[0])
        guard let result = runScan(StdlibTemplateInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.line <= UInt64(Int.max), result.reason <= UInt64(Int.max) else { return nil }
        if result.status == 0 {
            return .some((errorLine: Int(result.line), reason: Int(result.reason), lines: []))
        }
        let triples = result.triples
        guard triples.count == 3 * lineCount else { return nil }
        var lines: [StdlibTemplatePlanLine] = []
        for i in 0 ..< lineCount {
            guard triples[3 * i] <= UInt64(Int.max) else { return nil }
            lines.append(StdlibTemplatePlanLine(
                role: Int(triples[3 * i]),
                conditionMask: triples[3 * i + 1],
                keepsListed: triples[3 * i + 2] == 1
            ))
        }
        return .some((errorLine: -1, reason: 0, lines: lines))
    }
}
