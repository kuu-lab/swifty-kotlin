import Foundation

extension LeanParser {
    static func anonymousFunctionStart(_ input: [UInt64]) -> Bool? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(AnonymousFunctionStartInput(tokens: Array(input.dropFirst()))) else { return nil }
        return result.accepted
    }
}
