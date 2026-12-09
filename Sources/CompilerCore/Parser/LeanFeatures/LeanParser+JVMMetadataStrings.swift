import Foundation

extension LeanParser {
    struct JVMMetadataStringRecord {
        let count: Int
        let literal: ArraySlice<UInt8>?
        let predefined: Int?
        let substring: [Int]
        let replacement: [Int]
        let operation: Int
    }

    private typealias JVMMetadataStrings = @convention(c) (
        UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt64>?

    private static let jvmMetadataStringsEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_metadata_strings", as: JVMMetadataStrings.self
    )

    static func resolveJVMMetadataStrings(_ strings: [String], records: [JVMMetadataStringRecord]) -> [String]? {
        guard let resolve = jvmMetadataStringsEntry else {
            preconditionFailure("Lean JVM metadata string resolution is unavailable")
        }

        func optionalWord(_ value: Int?) -> UInt64 {
            value.map { UInt64($0) + 1 } ?? 0
        }

        var input = [UInt64(strings.count), UInt64(records.count)]
        for string in strings {
            let units = string.utf16
            input.append(UInt64(units.count))
            input.append(contentsOf: units.lazy.map(UInt64.init))
        }
        for record in records {
            input.append(contentsOf: [
                UInt64(record.count),
                optionalWord(record.predefined),
                UInt64(record.operation),
                optionalWord(record.substring.first),
                optionalWord(record.substring.dropFirst().first),
                optionalWord(record.replacement.first),
                optionalWord(record.replacement.dropFirst().first),
                optionalWord(record.literal?.count),
            ])
            if let literal = record.literal {
                input.append(contentsOf: literal.lazy.map(UInt64.init))
            }
        }

        var written = 0
        guard let pointer = input.withUnsafeBufferPointer({ resolve($0.baseAddress, $0.count, &written) }) else {
            return nil
        }
        defer { free(pointer) }
        var output = UnsafeBufferPointer(start: pointer, count: written)[...]
        var names: [String] = []
        names.reserveCapacity(strings.count)
        for _ in strings {
            guard let replace = output.popFirst(), replace <= 1,
                  let length = output.popFirst(), length <= output.count
            else { return nil }
            let units = output.prefix(Int(length))
            let name = String(decoding: units.lazy.map(UInt16.init), as: UTF16.self)
            // Foundation preserves a dollar sign when it is part of a larger grapheme.
            names.append(replace == 1 ? name.replacingOccurrences(of: "$", with: ".") : name)
            output = output.dropFirst(Int(length))
        }
        return output.isEmpty ? names : nil
    }
}
