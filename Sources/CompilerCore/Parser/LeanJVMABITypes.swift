public enum JVMValueType: Hashable, Sendable {
    case int, long, float, double, boolean, byte, short, char, uint, ulong, ubyte, ushort, string, unit
    case unsignedArray(PrimitiveType, nullable: Bool)
    case reference(String, nullable: Bool, platform: Bool = false)

    public var descriptor: String {
        switch self {
        case .int, .uint: "I"
        case .byte, .ubyte: "B"
        case .short, .ushort: "S"
        case .char: "C"
        case let .unsignedArray(p, _): "[" + JVMValueType.primitive(p).descriptor
        case .long, .ulong: "J"
        case .float: "F"
        case .double: "D"
        case .boolean: "Z"
        case .string: "Ljava/lang/String;"
        case .unit: "V"
        case let .reference(name, _, _): name.hasPrefix("[") ? name : "L" + name + ";"
        }
    }
    public var width: Int { self == .unit ? 0 : (self == .long || self == .ulong || self == .double ? 2 : 1) }
    var withBoxedUnit: JVMValueType {
        self == .unit ? .reference("kotlin/Unit", nullable: false) : self
    }
    public var isNumeric: Bool { [.int, .long, .float, .double, .byte, .short, .char, .uint, .ulong, .ubyte, .ushort].contains(self) }
    var numericCarrier: JVMValueType? {
        if isNumeric { return self }
        return switch referenceName {
        case "java/lang/Byte": .byte
        case "java/lang/Short": .short
        case "java/lang/Character": .char
        case "java/lang/Integer": .int
        case "java/lang/Long": .long
        case "java/lang/Float": .float
        case "java/lang/Double": .double
        case "kotlin/UByte": .ubyte
        case "kotlin/UShort": .ushort
        case "kotlin/UInt": .uint
        case "kotlin/ULong": .ulong
        default: nil
        }
    }
    public var referenceName: String? {
        if self == .string { return "java/lang/String" }
        if case .unsignedArray = self { return descriptor }
        if case let .reference(name, _, _) = self { return name }
        return nil
    }
    public var isPlatform: Bool {
        if case let .reference(_, _, platform) = self { return platform }
        return false
    }
    public var isNullable: Bool {
        if case let .reference(_, nullable, _) = self { return nullable }
        if case let .unsignedArray(_, nullable) = self { return nullable }
        return false
    }
}

extension JVMValueType {
    public static func primitive(_ p: PrimitiveType) -> JVMValueType {
        switch p {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .boolean: .boolean
        case .byte: .byte
        case .short: .short
        case .char: .char
        case .uint: .uint
        case .ulong: .ulong
        case .ubyte: .ubyte
        case .ushort: .ushort
        }
    }
    public var unsignedName: String? {
        switch self {
        case .uint: "kotlin/UInt"
        case .ulong: "kotlin/ULong"
        case .ubyte: "kotlin/UByte"
        case .ushort: "kotlin/UShort"
        case let .unsignedArray(p, _): "kotlin/" + p.kotlinName + "Array"
        case let .reference(name, _, _) where ["kotlin/UInt", "kotlin/ULong", "kotlin/UByte", "kotlin/UShort", "kotlin/UIntArray", "kotlin/ULongArray", "kotlin/UByteArray", "kotlin/UShortArray"].contains(name): name
        default: nil
        }
    }
    public var stackType: JVMValueType {
        if self == .ulong { return .long }
        if [.byte, .short, .char, .uint, .ubyte, .ushort].contains(self) { return .int }
        return self
    }
    public var boxName: String? {
        switch self {
        case .uint, .ulong, .ubyte, .ushort, .unsignedArray: return unsignedName
        default: break
        }
        switch self {
        case .int: return "java/lang/Integer"
        case .long: return "java/lang/Long"
        case .float: return "java/lang/Float"
        case .double: return "java/lang/Double"
        case .boolean: return "java/lang/Boolean"
        case .byte: return "java/lang/Byte"
        case .short: return "java/lang/Short"
        case .char: return "java/lang/Character"
        default: return nil
        }
    }
    public var stringParameter: JVMValueType {
        if unsignedName != nil { return .reference("java/lang/Object", nullable: true) }
        return [.byte, .short].contains(self) ? .int : (referenceName != nil && self != .string ? .reference("java/lang/Object", nullable: true) : self)
    }
}

package enum JVMModifiedUTF8 {
    package enum Failure: Error, CustomStringConvertible {
        case lengthLimit
        case malformed(consumed: Int)
        case bridgeUnavailable

        package var description: String {
            switch self {
            case .lengthLimit: "A JVM string constant exceeds 65535 modified UTF-8 bytes."
            case let .malformed(consumed): "Malformed modified UTF-8 after consuming \(consumed) bytes."
            case .bridgeUnavailable: "Unable to run the bundled Lean Modified UTF-8 codec."
            }
        }
    }

    package static func encode(_ units: [UInt16]) throws -> [UInt8] {
        try LeanParser.encodeModifiedUTF8(units)
    }

    package static func decode(_ bytes: UnsafeBufferPointer<UInt8>) throws -> [UInt16] {
        try LeanParser.decodeModifiedUTF8(bytes)
    }
}

package struct JVMFrontendError: Error {
    package let message: String
    package var range: SourceRange?

    package init(message: String, range: SourceRange? = nil) {
        self.message = message
        self.range = range
    }
}
