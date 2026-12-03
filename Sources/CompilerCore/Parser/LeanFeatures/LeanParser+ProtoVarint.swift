import Foundation

extension LeanParser {
    private static let decodeProtoVarintEntry = featureSymbol("kswiftk_lean_parser_proto_varint", as: DecodeProtoVarint.self)

    private typealias DecodeProtoVarint = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt64>) -> UInt64

    static func decodeProtoVarint(
        _ bytes: ArraySlice<UInt8>, at position: Int
    ) -> (result: Result<UInt64, KlibFormatError>, consumed: Int)? {
        guard let decodeProtoVarint = decodeProtoVarintEntry else { return nil }
        let remaining = bytes.endIndex - position
        let offset = position - bytes.startIndex
        var value: UInt64 = 0
        let code = bytes.withUnsafeBufferPointer { input in
            decodeProtoVarint(input.baseAddress?.advanced(by: offset), remaining, &value)
        }
        let consumed = Int(code & 0xF)
        guard consumed <= min(10, remaining) else { return nil }
        switch code >> 4 {
        case 0: return (.success(value), consumed)
        case 1: return (.failure(.corruptProto("truncated varint")), consumed)
        case 2: return (.failure(.corruptProto("varint exceeds 64 bits")), consumed)
        default: return nil
        }
    }
}
