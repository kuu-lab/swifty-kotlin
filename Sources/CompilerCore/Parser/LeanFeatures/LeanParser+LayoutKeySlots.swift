import Foundation

extension LeanParser {
    private typealias LayoutKeySlotsParseCall = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let layoutKeySlotsParseEntry = featureSymbol(
        "kswiftk_lean_parser_layout_key_slots_parse", as: LayoutKeySlotsParseCall.self
    )

    struct LayoutKeySlotPair: Equatable {
        var keyStart: Int
        var keyEnd: Int
        var slot: Int
    }

    enum LayoutKeySlotWarningReason: Int, Equatable {
        case missingAt = 1
        case trailingAt = 2
        case integerConversion = 3
        case emptyKey = 4
    }

    struct LayoutKeySlotWarning: Equatable {
        var entryStart: Int
        var entryEnd: Int
        var reason: LayoutKeySlotWarningReason
    }

    struct LayoutKeySlotParse: Equatable {
        var pairs: [LayoutKeySlotPair]
        var warnings: [LayoutKeySlotWarning]
    }

    private static func signedInteger(negative: UInt64, magnitude: UInt64) -> Int? {
        if negative == 0 {
            guard magnitude <= UInt64(Int.max) else { return nil }
            return Int(magnitude)
        }
        let minimumMagnitude = UInt64(Int.max) + 1
        if magnitude == minimumMagnitude { return Int.min }
        guard magnitude <= UInt64(Int.max) else { return nil }
        return -Int(magnitude)
    }

    static func parseLayoutKeySlots(_ bytes: [UInt8], separator: UInt8) -> LayoutKeySlotParse? {
        guard let call = layoutKeySlotsParseEntry else { return nil }
        var output = Array(repeating: UInt64.max, count: 2 + bytes.count * 4)
        let written = bytes.withUnsafeBufferPointer { buffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(buffer.baseAddress, buffer.count, separator, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 2, written <= UInt64(output.count) else { return nil }
        let wordCount = Int(written)
        let pairCount = Int(output[0])
        let warningCount = Int(output[1])
        guard pairCount >= 0, warningCount >= 0,
              wordCount == 2 + pairCount * 4 + warningCount * 3
        else { return nil }

        var cursor = 2
        var pairs: [LayoutKeySlotPair] = []
        pairs.reserveCapacity(pairCount)
        for _ in 0 ..< pairCount {
            let keyStart = Int(output[cursor])
            let keyEnd = Int(output[cursor + 1])
            guard keyStart >= 0, keyStart < keyEnd, keyEnd <= bytes.count,
                  let slot = signedInteger(negative: output[cursor + 2], magnitude: output[cursor + 3])
            else { return nil }
            pairs.append(LayoutKeySlotPair(keyStart: keyStart, keyEnd: keyEnd, slot: slot))
            cursor += 4
        }

        var warnings: [LayoutKeySlotWarning] = []
        warnings.reserveCapacity(warningCount)
        for _ in 0 ..< warningCount {
            let entryStart = Int(output[cursor])
            let entryEnd = Int(output[cursor + 1])
            guard entryStart >= 0, entryStart < entryEnd, entryEnd <= bytes.count,
                  let reason = LayoutKeySlotWarningReason(rawValue: Int(output[cursor + 2]))
            else { return nil }
            warnings.append(LayoutKeySlotWarning(entryStart: entryStart, entryEnd: entryEnd, reason: reason))
            cursor += 3
        }
        return LayoutKeySlotParse(pairs: pairs, warnings: warnings)
    }

    private typealias ImportedNominalLayoutValidateCall = @convention(c) (
        UnsafePointer<UInt8>?, Int, Int, UInt8
    ) -> UInt8

    private static let importedNominalLayoutValidateEntry = featureSymbol(
        "kswiftk_lean_parser_imported_nominal_layout_validate", as: ImportedNominalLayoutValidateCall.self
    )

    enum ImportedNominalLayoutValueKind: UInt8 {
        case dimension = 0
        case legacySlots = 1
        case vtableSlots = 2
    }

    static func validateImportedNominalLayoutValue(
        _ value: Substring,
        kind: ImportedNominalLayoutValueKind,
        maximum: Int
    ) -> Bool? {
        guard let call = importedNominalLayoutValidateEntry else { return nil }
        // An ASCII scalar inside a larger grapheme was not a standalone Swift Character delimiter.
        let bytes = value.utf8.allSatisfy { $0 < 0x80 }
            ? Array(value.utf8)
            : value.map { $0.asciiValue ?? 0x80 }
        let result = bytes.withUnsafeBufferPointer {
            call($0.baseAddress, $0.count, maximum, kind.rawValue)
        }
        guard result <= 1 else { return nil }
        return result == 1
    }
}
