/// Decode a descriptor only after the authoritative scanner supplies byte ends.
package enum JVMDescriptorDecoder {
    package enum Failure: Error, Equatable, CustomStringConvertible {
        case malformed
        case bridgeUnavailable

        package var description: String {
            switch self {
            // Preserve the diagnostic text formerly forwarded from the reader.
            case .malformed: "Invalid()"
            case .bridgeUnavailable: "Unable to run the bundled Lean method descriptor parser."
            }
        }
    }
    package static func decode(
        _ descriptor: String,
        scanEnds: (UnsafeBufferPointer<UInt8>) -> [Int]?
    ) throws -> ([JVMValueType], JVMValueType) {
        var descriptor = descriptor
        return try descriptor.withUTF8 { bytes in
            guard let ends = scanEnds(bytes) else { throw Failure.bridgeUnavailable }
            guard let resultEnd = ends.last, resultEnd == bytes.count else { throw Failure.malformed }
            var start = 1
            var parameters: [JVMValueType] = []
            for end in ends.dropLast() {
                guard start < end, end < resultEnd else { throw Failure.malformed }
                parameters.append(try valueType(bytes[start..<end]))
                start = end
            }
            // Parameter ends exclude the closing parenthesis.
            let resultStart = start + 1
            guard resultStart < resultEnd else { throw Failure.malformed }
            return (parameters, try valueType(bytes[resultStart..<resultEnd]))
        }
    }

    private static func valueType(_ slice: Slice<UnsafeBufferPointer<UInt8>>) throws -> JVMValueType {
        switch slice.first {
        case 66: return .byte
        case 83: return .short
        case 67: return .char
        case 73: return .int
        case 74: return .long
        case 70: return .float
        case 68: return .double
        case 90: return .boolean
        case 86: return .unit
        case 91: return .reference(String(decoding: slice, as: UTF8.self), nullable: true)
        case 76: return .reference(String(decoding: slice.dropFirst().dropLast(), as: UTF8.self), nullable: true)
        default: throw Failure.malformed
        }
    }
}
