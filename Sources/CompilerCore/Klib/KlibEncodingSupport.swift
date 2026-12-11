import RuntimeABI

package struct KlibFunctionTypeShape {
    package let arity: Int
    package let isSuspend: Bool

    package init?(classifierName: String) {
        guard let shape = LeanParser.klibFunctionTypeShape(classifierName) else { return nil }
        self.arity = shape.arity
        self.isSuspend = shape.isSuspend
    }
}

/// Kotlin IR string tables use WobblyTF8: UTF-8 extended to preserve an
/// isolated UTF-16 surrogate as a three-byte sequence. Swift's UTF-8 decoder
/// replaces those sequences, so decode to code units before forming text or
/// the runtime's lossless string-literal representation.
package enum KlibStringEncoding {
    package static func codeUnits(_ bytes: ArraySlice<UInt8>) throws -> [UInt16] {
        switch LeanParser.klibWobblyTF8Decode(bytes) {
        case .success(let units):
            return units
        case .invalidLeadingByte:
            throw KlibFormatError.corruptChunk("invalid WobblyTF8 leading byte")
        case .truncated:
            throw KlibFormatError.corruptChunk("truncated WobblyTF8 string")
        case .invalidContinuationByte:
            throw KlibFormatError.corruptChunk("invalid WobblyTF8 continuation byte")
        case .invalidCodePoint:
            throw KlibFormatError.corruptChunk("invalid WobblyTF8 code point")
        }
    }

    package static func text(_ bytes: ArraySlice<UInt8>) throws -> String {
        String(decoding: try codeUnits(bytes), as: UTF16.self)
    }

    package static func literal(_ bytes: ArraySlice<UInt8>) throws -> String {
        KotlinStringSurrogateEncoding.fromUTF16CodeUnits(try codeUnits(bytes))
    }
}
