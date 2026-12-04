import Foundation

package struct LeanLinkerForceLoadPlan: Equatable {
    package let valid: Bool
    package let forceLoadedPaths: [String]
    package let keptArguments: [String]
}

package func planMacOSLinkerForceLoadsWithLean(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
    LeanParser.linkerForceLoadPlan(arguments)
}

extension LeanParser {
    private static let linkerForceLoadPlanEntry = featureSymbol(
        "kswiftk_lean_parser_linker_force_load_plan", as: WordPlan.self
    )

    /// Runs the Lean one-pass `-force_load` pair plan. UTF-8 bytes are
    /// transported one per word; all pair extraction, removal, ordering, and
    /// validity decisions are made by Lean.
    static func linkerForceLoadPlan(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
        guard let entry = linkerForceLoadPlanEntry else { return nil }
        var input: [UInt64] = [UInt64(arguments.count)]
        for argument in arguments {
            let bytes = Array(argument.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        // No argument appears in both output arrays: a valid extracted path is
        // removed from the kept arguments, so the serialized output is bounded
        // by the input stream plus the three output header words.
        var output = [UInt64](repeating: 0, count: input.count + 8)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 3, written <= UInt64(output.count) else { return nil }
        let count = Int(written)
        guard output[0] <= 1, output[1] <= UInt64(Int.max), output[2] <= UInt64(Int.max) else { return nil }

        func decodeString(at offset: inout Int) -> String? {
            guard offset < count else { return nil }
            let byteCountWord = output[offset]
            guard byteCountWord <= UInt64(Int.max) else { return nil }
            let byteCount = Int(byteCountWord)
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            offset += byteCount
            return String(decoding: bytes, as: UTF8.self)
        }
        func decodeStrings(_ expectedCount: Int, at offset: inout Int) -> [String]? {
            var strings: [String] = []
            strings.reserveCapacity(expectedCount)
            for _ in 0 ..< expectedCount {
                guard let string = decodeString(at: &offset) else { return nil }
                strings.append(string)
            }
            return strings
        }

        var offset = 3
        guard let paths = decodeStrings(Int(output[1]), at: &offset),
              let kept = decodeStrings(Int(output[2]), at: &offset),
              offset == count
        else { return nil }
        return LeanLinkerForceLoadPlan(valid: output[0] == 1, forceLoadedPaths: paths, keptArguments: kept)
    }
}
