import Foundation

extension LeanParser {
    enum MetadataConstTag: UInt8 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case float = 4
        case double = 5
        case char = 6
        case bool = 7
        case string = 8
    }

    private typealias EncodeMetadataConst = @convention(c) (
        UInt8, UInt64, UnsafePointer<UInt8>?, Int,
        UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, UnsafeMutablePointer<Int>
    ) -> Int32

    private typealias DecodeMetadataConst = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>, UnsafeMutablePointer<UInt64>,
        UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>, UnsafeMutablePointer<Int>
    ) -> Int32

    private static let encodeMetadataConstEntry = featureSymbol(
        "kswiftk_lean_parser_encode_metadata_const", as: EncodeMetadataConst.self
    )
    private static let decodeMetadataConstEntry = featureSymbol(
        "kswiftk_lean_parser_decode_metadata_const", as: DecodeMetadataConst.self
    )

    static func encodeMetadataConst(_ tag: MetadataConstTag, word: UInt64, text: String = "") -> String {
        guard let encode = encodeMetadataConstEntry else {
            preconditionFailure("Lean metadata constant encoder is unavailable")
        }
        var output: UnsafeMutablePointer<UInt8>?
        var count = 0
        var text = text
        let status = text.withUTF8 { input in
            encode(tag.rawValue, word, input.baseAddress, input.count, &output, &count)
        }
        precondition(status == 1, "Lean metadata constant encoding failed")
        defer { free(output) }
        return String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
    }

    static func decodeMetadataConst(_ encoded: String) -> (tag: MetadataConstTag, word: UInt64, text: String)? {
        guard let decode = decodeMetadataConstEntry else {
            preconditionFailure("Lean metadata constant decoder is unavailable")
        }
        var rawTag: UInt8 = 0
        var word: UInt64 = 0
        var output: UnsafeMutablePointer<UInt8>?
        var count = 0
        var encoded = encoded
        let status = encoded.withUTF8 { input in
            decode(input.baseAddress, input.count, &rawTag, &word, &output, &count)
        }
        guard status != 0 else { return nil }
        precondition(status == 1, "Lean metadata constant decoding failed")
        defer { free(output) }
        guard let tag = MetadataConstTag(rawValue: rawTag) else {
            preconditionFailure("Lean returned an invalid metadata constant tag")
        }
        let text = String(decoding: UnsafeBufferPointer(start: output, count: count), as: UTF8.self)
        return (tag, word, text)
    }
}
