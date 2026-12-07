import Foundation

public enum LeanExternalCalleePlanner {
    package static let canonicalStringLengthName = "__kk_string_struct_get_length"

    public enum CalleeKind: UInt64 {
        case ordinary = 0
        case stringLength = 1
        case bitwiseAnd = 2
        case bitwiseOr = 3
        case bitwiseXor = 4
        case doubleRoundToInt = 5
        case floatRoundToInt = 6
        case doubleRoundToLong = 7
        case floatRoundToLong = 8
        case assert = 9
        case assertLazy = 10
    }

    public enum PrimitiveAlias: UInt64 {
        case none = 0
        case bitwiseAnd = 1
        case bitwiseOr = 2
        case bitwiseXor = 3
        case doubleRoundToInt = 4
        case floatRoundToInt = 5
        case doubleRoundToLong = 6
        case floatRoundToLong = 7
        case preconditionAssert = 8
        case preconditionAssertLazy = 9

        public var runtimeName: String {
            switch self {
            case .none: ""
            case .bitwiseAnd: "kk_bitwise_and"
            case .bitwiseOr: "kk_bitwise_or"
            case .bitwiseXor: "kk_bitwise_xor"
            case .doubleRoundToInt: "kk_double_roundToInt"
            case .floatRoundToInt: "kk_float_roundToInt"
            case .doubleRoundToLong: "kk_double_roundToLong"
            case .floatRoundToLong: "kk_float_roundToLong"
            case .preconditionAssert: "kk_precondition_assert"
            case .preconditionAssertLazy: "kk_precondition_assert_lazy"
            }
        }
    }

    public static func kind(for calleeName: String) -> CalleeKind {
        switch calleeName {
        case "length", "__kk_string_struct_get_length", "kk_string_struct_get_length":
            .stringLength
        case "and": .bitwiseAnd
        case "or": .bitwiseOr
        case "xor": .bitwiseXor
        case "__doubleRoundToInt": .doubleRoundToInt
        case "__floatRoundToInt": .floatRoundToInt
        case "__doubleRoundToLong": .doubleRoundToLong
        case "__floatRoundToLong": .floatRoundToLong
        case "__assert": .assert
        case "__assertLazy": .assertLazy
        default: .ordinary
        }
    }

    public static func effectiveEntryKey(
        rawKey: UInt64,
        canonicalStringLengthKey: UInt64,
        kind: CalleeKind,
        argumentCount: Int
    ) -> UInt64? {
        LeanParser.externalCalleeEntryKey(
            rawKey: rawKey,
            canonicalStringLengthKey: canonicalStringLengthKey,
            kind: kind.rawValue,
            argumentCount: argumentCount
        )
    }

    public enum EntrySelection {
        case raw
        case canonicalStringLength
    }

    public static func selectEntry(
        kind: CalleeKind,
        argumentCount: Int
    ) -> EntrySelection? {
        guard let key = effectiveEntryKey(
            rawKey: 0,
            canonicalStringLengthKey: 1,
            kind: kind,
            argumentCount: argumentCount
        ) else { return nil }
        return switch key {
        case 0: .raw
        case 1: .canonicalStringLength
        default: nil
        }
    }

    package static func maxArgumentCounts(
        for calls: some Sequence<(name: String, argumentCount: Int)>
    ) -> [String: Int]? {
        var names = [canonicalStringLengthName]
        var entries = [canonicalStringLengthName: (key: UInt64(0), kind: CalleeKind.stringLength)]
        var input: [UInt64] = []
        for (name, argumentCount) in calls where !name.isEmpty {
            guard let count = UInt64(exactly: argumentCount) else { return nil }
            let entry: (key: UInt64, kind: CalleeKind)
            if let existing = entries[name] {
                entry = existing
            } else {
                entry = (UInt64(names.count), kind(for: name))
                entries[name] = entry
                names.append(name)
            }
            input.append(entry.key)
            input.append(entry.kind.rawValue)
            input.append(count)
        }
        guard !input.isEmpty else { return [:] }
        guard let output = LeanParser.externalCalleeMaxArgumentCounts(input, outputCapacity: names.count * 2)
        else { return nil }

        var maxima: [String: Int] = [:]
        maxima.reserveCapacity(output.count / 2)
        for index in stride(from: 0, to: output.count, by: 2) {
            guard output[index] < UInt64(names.count),
                  let count = Int(exactly: output[index + 1])
            else { return nil }
            let name = names[Int(output[index])]
            maxima[name] = count
        }
        return maxima
    }

    public static func primitiveAlias(
        for kind: CalleeKind,
        hasValidResolvedSymbol: Bool
    ) -> PrimitiveAlias? {
        guard let encoded = LeanParser.externalCalleePrimitiveAlias(
            kind: UInt8(kind.rawValue),
            hasValidResolvedSymbol: hasValidResolvedSymbol ? 1 : 0
        ) else { return nil }
        return PrimitiveAlias(rawValue: UInt64(encoded))
    }
}
