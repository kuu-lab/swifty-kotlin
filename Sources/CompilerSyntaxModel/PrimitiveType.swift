public enum PrimitiveType: String, Hashable, Sendable, Codable {
    case boolean
    case char
    case int
    case long
    case float
    case double
    case uint
    case ulong
    case ubyte
    case ushort
    case byte
    case short
}

public extension PrimitiveType {
    var kotlinName: String {
        switch self {
        case .boolean: "Boolean"
        case .char: "Char"
        case .int: "Int"
        case .long: "Long"
        case .float: "Float"
        case .double: "Double"
        case .uint: "UInt"
        case .ulong: "ULong"
        case .ubyte: "UByte"
        case .ushort: "UShort"
        case .byte: "Byte"
        case .short: "Short"
        }
    }
}
