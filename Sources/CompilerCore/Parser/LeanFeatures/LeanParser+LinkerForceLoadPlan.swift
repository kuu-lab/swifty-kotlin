import Foundation

package struct LeanLinkerForceLoadPlan: Equatable {
    package let valid: Bool
    package let forceLoadedPaths: [String]
    package let keptArguments: [String]
}

package func planMacOSLinkerForceLoadsWithLean(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
    LeanParser.linkerForceLoadPlan(arguments)
}

package func acceptsMacOSLinkerArgumentsWithLean(
    executable: String, arguments: [String], outputMarker: String, fromDriver: Bool
) -> Bool? {
    LeanParser.linkerArgumentShape(
        executable: executable, arguments: arguments, outputMarker: outputMarker, fromDriver: fromDriver
    )
}

extension LeanParser {
    private static let linkerArgumentShapeEntry = featureSymbol(
        "kswiftk_lean_parser_linker_argument_shape", as: WordPlan.self
    )

    static func linkerArgumentShape(
        executable: String, arguments: [String], outputMarker: String, fromDriver: Bool
    ) -> Bool? {
        guard let entry = linkerArgumentShapeEntry else { return nil }
        let pathComponent = URL(fileURLWithPath: executable).lastPathComponent
        let argumentInitials = String(decoding: arguments.map { $0.first?.asciiValue ?? 0 }, as: UTF8.self)
        var input: [UInt64] = [fromDriver ? 1 : 0, UInt64(executable.first?.asciiValue ?? 0)]
        input.append(contentsOf: linkerArgumentWords([pathComponent, outputMarker, argumentInitials] + arguments))
        var accepted: UInt64 = 0
        let written = input.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return UInt64.max }
            return entry(base, buffer.count, &accepted, 1)
        }
        guard written == 1, accepted <= 1 else { return nil }
        return accepted == 1
    }

    private static func linkerArgumentWords(_ arguments: [String]) -> [UInt64] {
        var words: [UInt64] = [UInt64(arguments.count)]
        for argument in arguments {
            let bytes = argument.utf8
            words.append(UInt64(bytes.count))
            words.append(contentsOf: bytes.lazy.map(UInt64.init))
        }
        return words
    }

    private static let linkerForceLoadPlanEntry = featureSymbol(
        "kswiftk_lean_parser_linker_force_load_plan", as: WordPlan.self
    )

    /// Runs the Lean one-pass `-force_load` pair plan. UTF-8 bytes are
    /// transported one per word; all pair extraction, removal, ordering, and
    /// validity decisions are made by Lean.
    static func linkerForceLoadPlan(_ arguments: [String]) -> LeanLinkerForceLoadPlan? {
        guard let entry = linkerForceLoadPlanEntry else { return nil }
        let input = linkerArgumentWords(arguments)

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
