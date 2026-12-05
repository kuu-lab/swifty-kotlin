import Foundation

extension LeanParser {
    private static func androidSDKVersionDecision(operation: UInt64, _ lhs: String, _ rhs: String) -> Bool? {
        let leftBytes = Array(lhs.utf8)
        let rightBytes = Array(rhs.utf8)
        var input: [UInt64] = [operation, UInt64(leftBytes.count), UInt64(rightBytes.count)]
        input.append(contentsOf: leftBytes.map(UInt64.init))
        input.append(contentsOf: rightBytes.map(UInt64.init))
        guard let result = runScan(
            AndroidSDKVersionInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.result <= 1 else { return nil }
        return result.result == 1
    }

    static func androidSDKPlatformVersionMatches(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 0, lhs, rhs)
    }

    static func androidSDKVersionAscending(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 1, lhs, rhs)
    }
}
