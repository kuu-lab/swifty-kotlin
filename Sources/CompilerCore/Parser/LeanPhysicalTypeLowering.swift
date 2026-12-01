import Foundation

public enum LeanPhysicalTypeLowering {
    public enum PhysicalRepr: UInt64, Equatable, Sendable {
        case int64Scalar = 0
        case stringStructAggregate = 1
    }

    public enum StringField: UInt64, Equatable, Sendable {
        case data = 0
        case length = 1
        case byteCount = 2
        case hash = 3
    }

    public static func physicalRepr(isStringStruct: Bool) -> PhysicalRepr? {
        guard let encoded = LeanParser.physicalRepr(isStringStruct: isStringStruct) else { return nil }
        return PhysicalRepr(rawValue: encoded)
    }

    public static func fallbackPhysicalRepr(isStringStruct: Bool) -> PhysicalRepr {
        isStringStruct ? .stringStructAggregate : .int64Scalar
    }

    public static func authoritativeRepr(isStringStruct: Bool) -> PhysicalRepr {
        physicalRepr(isStringStruct: isStringStruct) ?? fallbackPhysicalRepr(isStringStruct: isStringStruct)
    }

    public static func usesIntegerZero(isStringStruct: Bool) -> Bool {
        authoritativeRepr(isStringStruct: isStringStruct) == .int64Scalar
    }

    public static func fieldIndex(_ field: StringField) -> Int? {
        guard let index = LeanParser.physicalFieldIndex(field.rawValue), index <= 3 else { return nil }
        return Int(index)
    }

    public static func fallbackFieldIndex(_ field: StringField) -> Int {
        switch field {
        case .data: return 0
        case .length: return 1
        case .byteCount: return 2
        case .hash: return 3
        }
    }

    public static func authoritativeFieldIndex(_ field: StringField) -> Int {
        fieldIndex(field) ?? fallbackFieldIndex(field)
    }
}
