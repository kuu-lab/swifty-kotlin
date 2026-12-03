import Foundation

extension LeanParser {
    private typealias LambdaDestructuringEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let lambdaDestructuringEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_destructuring", as: LambdaDestructuringEntry.self
    )

    struct LambdaDestructuringEntryPlan {
        let nameIndex: Int
        let hasValVar: Bool
        let mutable: Bool
        let propertyIndex: Int?
    }

    static func lambdaDestructuringEntries(_ words: [UInt64]) -> [LambdaDestructuringEntryPlan]? {
        guard let entry = lambdaDestructuringEntry else { return nil }
        guard !words.isEmpty else { return [] }
        var output = [UInt64](repeating: 0, count: 4 * words.count)
        let written = words.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { buffer in
                entry(input.baseAddress, input.count, buffer.baseAddress, buffer.count)
            }
        }
        guard written <= UInt64(output.count), written.isMultiple(of: 4) else { return nil }
        var entries: [LambdaDestructuringEntryPlan] = []
        for base in stride(from: 0, to: Int(written), by: 4) {
            let property = output[base + 3]
            guard output[base] < UInt64(words.count), property <= UInt64(words.count) else { return nil }
            entries.append(.init(
                nameIndex: Int(output[base]),
                hasValVar: output[base + 1] != 0,
                mutable: output[base + 2] != 0,
                propertyIndex: property == 0 ? nil : Int(property) - 1
            ))
        }
        return entries
    }
}
