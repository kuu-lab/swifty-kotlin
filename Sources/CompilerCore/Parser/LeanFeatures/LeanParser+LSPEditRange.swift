import Foundation

extension LeanParser {
    static func lspOverrideInsertion(_ input: [UInt64]) -> UInt64?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(LSPEditRangeOverrideInput(words: Array(input.dropFirst()))) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some(result.pos)
    }

    static func lspConstRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(LSPEditRangeConstInput(words: Array(input.dropFirst()))) else { return nil }
        if result.status == 0 { return .some(nil) }
        return .some((result.first, result.second))
    }
}

public enum LeanLSPEditRange {
    public static func overrideInsertion(_ input: [UInt64]) -> UInt64?? {
        LeanParser.lspOverrideInsertion(input)
    }

    public static func constRemoval(_ input: [UInt64]) -> (UInt64, UInt64)?? {
        LeanParser.lspConstRemoval(input)
    }
}
