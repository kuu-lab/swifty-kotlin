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

    static func decode(_ bytes: UnsafeBufferPointer<UInt8>) throws -> [UInt16] {
        try LeanParser.decodeModifiedUTF8(bytes)
    }
}
