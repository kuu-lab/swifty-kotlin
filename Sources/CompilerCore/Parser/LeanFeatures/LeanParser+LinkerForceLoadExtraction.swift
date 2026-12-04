import Foundation

package struct LeanMacOSLinkerForceLoadExtraction: Equatable {
    package let forceLoadedPaths: [String]?
    package let argumentsWithoutForceLoads: [String]
}

package func extractMacOSLinkerForceLoadsWithLean(_ arguments: [String]) -> LeanMacOSLinkerForceLoadExtraction? {
    LeanParser.linkerForceLoadExtraction(arguments)
}

extension LeanParser {
    private static let linkerForceLoadExtractionEntry = featureSymbol(
        "kswiftk_lean_parser_linker_force_load_extraction", as: WordPlan.self
    )

    /// Runs the Lean force_load pair extraction. Strings are transported as
    /// length-prefixed UTF-8 bytes, one byte per word; scanning and validity
    /// decisions are in Lean.
    static func linkerForceLoadExtraction(_ arguments: [String]) -> LeanMacOSLinkerForceLoadExtraction? {
        guard let plan = linkerForceLoadExtractionEntry else { return nil }
        var input: [UInt64] = [UInt64(arguments.count)]
        for argument in arguments {
            let bytes = Array(argument.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var outputWords = [UInt64](repeating: 0, count: input.count + 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            outputWords.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress
                else { return UInt64.max }
                return plan(inputBase, input.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 3, written <= UInt64(outputWords.count) else { return nil }
        let writtenCount = Int(written)
        guard outputWords[0] <= 1 else { return nil }
        let valid = outputWords[0] == 1

        func readStrings(at offset: inout Int) -> [String]? {
            guard offset < writtenCount, outputWords[offset] <= UInt64(Int.max), outputWords[offset] <= UInt64(writtenCount)
            else { return nil }
            let count = Int(outputWords[offset])
            offset += 1
            var strings: [String] = []
            strings.reserveCapacity(count)
            for _ in 0 ..< count {
                guard offset < writtenCount, outputWords[offset] <= UInt64(Int.max) else { return nil }
                let length = Int(outputWords[offset])
                offset += 1
                guard offset + length <= writtenCount else { return nil }
                var bytes: [UInt8] = []
                bytes.reserveCapacity(length)
                for word in outputWords[offset ..< offset + length] {
                    guard word <= 255 else { return nil }
                    bytes.append(UInt8(word))
                }
                strings.append(String(decoding: bytes, as: UTF8.self))
                offset += length
            }
            return strings
        }

        var offset = 1
        guard let paths = readStrings(at: &offset),
              let kept = readStrings(at: &offset),
              offset == writtenCount
        else { return nil }
        return LeanMacOSLinkerForceLoadExtraction(
            forceLoadedPaths: valid ? paths : nil,
            argumentsWithoutForceLoads: kept
        )
    }
}
