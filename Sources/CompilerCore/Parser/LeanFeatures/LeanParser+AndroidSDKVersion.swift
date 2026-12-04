import Foundation

extension LeanParser {
    private static let androidSDKVersionEntry = featureSymbol(
        "kswiftk_lean_parser_android_sdk_version", as: WordPlan.self
    )

    private static func androidSDKVersionDecision(operation: UInt64, _ lhs: String, _ rhs: String) -> Bool? {
        guard let entry = androidSDKVersionEntry else { return nil }
        let leftBytes = Array(lhs.utf8)
        let rightBytes = Array(rhs.utf8)
        var input: [UInt64] = [operation, UInt64(leftBytes.count), UInt64(rightBytes.count)]
        input.append(contentsOf: leftBytes.map(UInt64.init))
        input.append(contentsOf: rightBytes.map(UInt64.init))
        var output: [UInt64] = [UInt64.max]
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written == 1, output[0] <= 1 else { return nil }
        return output[0] == 1
    }

    static func androidSDKPlatformVersionMatches(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 0, lhs, rhs)
    }

    static func androidSDKVersionAscending(_ lhs: String, _ rhs: String) -> Bool? {
        androidSDKVersionDecision(operation: 1, lhs, rhs)
    }
}
