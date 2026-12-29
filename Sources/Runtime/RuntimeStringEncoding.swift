import Foundation
import RuntimeABI

enum CharsetTag: Int {
    case utf8 = 0
    case iso8859_1 = 1
    case usASCII = 2
    case utf16 = 3
    case utf16be = 4
    case utf16le = 5
    case utf32 = 6
    case utf32be = 7
    case utf32le = 8
}

private func runtimeSignedByteValue(_ value: Int) -> Int {
    Int(Int8(bitPattern: UInt8(truncatingIfNeeded: value)))
}

private func runtimeMakeEncodedByteArray(_ values: [Int]) -> Int {
    let raw = runtimeMakeArrayRaw(values)
    runtimeRegisterArrayType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.ByteArray"))
    return raw
}

@_cdecl("__kk_string_toByteArray_flat")
public func __kk_string_toByteArray_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int
) -> Int {
    let source = runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    // The JDK default UTF-8 encoder replaces an isolated UTF-16 surrogate
    // with '?' (also used by the process-output encoder).
    return runtimeMakeEncodedByteArray(KotlinStringSurrogateEncoding.printableString(source).utf8.map { Int(Int8(bitPattern: $0)) })
}
@_cdecl("__kk_charset_utf_8")
public func __kk_charset_utf_8() -> Int { CharsetTag.utf8.rawValue }

@_cdecl("__kk_charset_iso_8859_1")
public func __kk_charset_iso_8859_1() -> Int { CharsetTag.iso8859_1.rawValue }

@_cdecl("__kk_charset_us_ascii")
public func __kk_charset_us_ascii() -> Int { CharsetTag.usASCII.rawValue }

@_cdecl("__kk_charset_utf_16")
public func __kk_charset_utf_16() -> Int { CharsetTag.utf16.rawValue }

@_cdecl("__kk_charset_utf_16be")
public func __kk_charset_utf_16be() -> Int { CharsetTag.utf16be.rawValue }

@_cdecl("__kk_charset_utf_16le")
public func __kk_charset_utf_16le() -> Int { CharsetTag.utf16le.rawValue }

@_cdecl("__kk_charset_utf_32")
public func __kk_charset_utf_32() -> Int { CharsetTag.utf32.rawValue }

@_cdecl("__kk_charset_utf_32be")
public func __kk_charset_utf_32be() -> Int { CharsetTag.utf32be.rawValue }

@_cdecl("__kk_charset_utf_32le")
public func __kk_charset_utf_32le() -> Int { CharsetTag.utf32le.rawValue }

@_cdecl("__kk_charset_name")
public func __kk_charset_name(_ charsetTag: Int) -> Int {
    guard let tag = CharsetTag(rawValue: charsetTag) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_charset_name unsupported charset ID \(charsetTag)")
    }
    let name: String
    switch tag {
    case .utf8: name = "UTF-8"
    case .iso8859_1: name = "ISO-8859-1"
    case .usASCII: name = "US-ASCII"
    case .utf16: name = "UTF-16"
    case .utf16be: name = "UTF-16BE"
    case .utf16le: name = "UTF-16LE"
    case .utf32: name = "UTF-32"
    case .utf32be: name = "UTF-32BE"
    case .utf32le: name = "UTF-32LE"
    }
    return runtimeMakeStringRaw(name)
}

func runtimeCharsetEncodedBytes(_ source: String, tag: CharsetTag) -> [Int] {
    // UTF-8 already has the shared JVM replacement encoder used by the
    // default whole-string and range encoding paths. Other charsets still
    // use the same scalar projection, computed only when needed.
    func projectedScalars() -> [UInt32?] {
        let units = runtimeKotlinStringUTF16CodeUnits(source)
        var scalars: [UInt32?] = []
        var index = 0
        while index < units.count {
            let first = UInt32(units[index])
            index += 1
            if (0xd800...0xdbff).contains(first) {
                if index < units.count, (0xdc00...0xdfff).contains(UInt32(units[index])) {
                    let second = UInt32(units[index])
                    index += 1
                    scalars.append(0x10000 + ((first - 0xd800) << 10) + second - 0xdc00)
                } else {
                    scalars.append(nil)
                }
            } else {
                scalars.append((0xdc00...0xdfff).contains(first) ? nil : first)
            }
        }
        return scalars
    }
    switch tag {
    case .utf8:
        return KotlinStringSurrogateEncoding.printableString(source).utf8.map(Int.init)
    case .iso8859_1, .usASCII:
        let maximum: UInt32 = tag == .iso8859_1 ? 0xff : 0x7f
        return projectedScalars().map { value in value.map { $0 <= maximum ? Int($0) : 63 } ?? 63 }
    case .utf16, .utf16be, .utf16le:
        let scalars = projectedScalars()
        guard !scalars.isEmpty else { return [] }
        var bytes = tag == .utf16 ? [0xfe, 0xff] : []
        for value in scalars {
            let value = value ?? 0xfffd
            func appendUnit(_ unit: UInt32) {
                let high = Int(unit >> 8)
                let low = Int(unit & 0xff)
                bytes.append(tag == .utf16le ? low : high)
                bytes.append(tag == .utf16le ? high : low)
            }
            if value < 0x10000 {
                appendUnit(value)
            } else {
                appendUnit(0xd800 + ((value - 0x10000) >> 10))
                appendUnit(0xdc00 + ((value - 0x10000) & 0x3ff))
            }
        }
        return bytes
    case .utf32, .utf32be, .utf32le:
        let scalars = projectedScalars()
        var bytes: [Int] = []
        bytes.reserveCapacity(scalars.count * 4)
        for value in scalars {
            let value = value ?? 0xfffd
            let b0 = Int(value >> 24)
            let b1 = Int((value >> 16) & 0xff)
            let b2 = Int((value >> 8) & 0xff)
            let b3 = Int(value & 0xff)
            if tag == .utf32le {
                bytes.append(b3)
                bytes.append(b2)
                bytes.append(b1)
                bytes.append(b0)
            } else {
                bytes.append(b0)
                bytes.append(b1)
                bytes.append(b2)
                bytes.append(b3)
            }
        }
        return bytes
    }
}

public func __kk_string_toByteArray_charset(_ strRaw: Int, _ charsetTag: Int) -> Int {
    let source = runtimeStringFromRawOrPanic(strRaw, caller: #function)
    guard let tag = CharsetTag(rawValue: charsetTag) else {
        return runtimeMakeListRaw(KotlinStringSurrogateEncoding.unicodeString(source).utf8.map { runtimeSignedByteValue(Int($0)) })
    }
    return runtimeMakeListRaw(runtimeCharsetEncodedBytes(source, tag: tag).map(runtimeSignedByteValue))
}

@_cdecl("__kk_string_toByteArray_charset_flat")
public func __kk_string_toByteArray_charset_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int,
    _ charsetTag: Int
) -> Int {
    let source = runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    guard let tag = CharsetTag(rawValue: charsetTag) else {
        return runtimeMakeEncodedByteArray(KotlinStringSurrogateEncoding.unicodeString(source).utf8.map { runtimeSignedByteValue(Int($0)) })
    }
    return runtimeMakeEncodedByteArray(runtimeCharsetEncodedBytes(source, tag: tag).map(runtimeSignedByteValue))
}
@_cdecl("__kk_string_encodeToByteArray_flat")
public func __kk_string_encodeToByteArray_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int
) -> Int {
    __kk_string_toByteArray_flat(data, length, byteCount, hash)
}

@_cdecl("__kk_string_encodeToByteArray_range_flat")
public func __kk_string_encodeToByteArray_range_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int,
    _ startIndex: Int,
    _ endIndex: Int
) -> Int {
    let source = runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    let slice = runtimeUTF16Substring(source, startIndex: startIndex, endIndex: endIndex)
    return runtimeMakeEncodedByteArray(KotlinStringSurrogateEncoding.printableString(slice).utf8.map { Int(Int8(bitPattern: $0)) })
}

// Both flat charset entrypoints return the canonical ByteArray directly.
@_cdecl("__kk_string_encodeToByteArray_charset_flat")
public func __kk_string_encodeToByteArray_charset_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int,
    _ charsetID: Int
) -> Int {
    __kk_string_toByteArray_charset_flat(data, length, byteCount, hash, charsetID)
}

private func runtimeByteArrayElements(from raw: Int) -> [Int]? {
    if let list = runtimeListBox(from: raw) {
        return list.elements
    }
    if let array = runtimeArrayBox(from: raw) {
        return array.elements
    }
    return nil
}

private func runtimeByteArrayRangeError(
    startIndex: Int,
    endIndex: Int,
    size: Int,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = runtimeAllocateIndexOutOfBoundsException(
        message: "startIndex=\(startIndex), endIndex=\(endIndex), size=\(size)"
    )
    return runtimeMakeStringRaw("")
}

func runtimeValidatedUTF8String(_ bytes: some Collection<UInt8>) -> String? {
    let decoded = String(decoding: bytes, as: UTF8.self)
    return decoded.utf8.elementsEqual(bytes) ? decoded : nil
}

private func runtimeDecodeUTF8Bytes(
    _ bytes: [UInt8],
    throwOnInvalidSequence: Bool,
    javaUTF8Semantics: Bool,
    outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    if javaUTF8Semantics {
        let result = runtimeDecodeJavaUTF8(bytes, stopOnMalformed: throwOnInvalidSequence)
        if throwOnInvalidSequence, let malformedLength = result.malformedLength {
            outThrown?.pointee = runtimeAllocateMalformedInputException(
                message: "Input length = \(malformedLength)"
            )
            return runtimeMakeStringRaw("")
        }
        return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(result.decoded))
    }
    if throwOnInvalidSequence {
        // Kotlin decodes a leading UTF-8 BOM as U+FEFF, not metadata.
        if let decoded = runtimeValidatedUTF8String(bytes) {
            return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(decoded))
        }
        outThrown?.pointee = runtimeAllocateMalformedInputException()
        return runtimeMakeStringRaw("")
    }
    return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(String(decoding: bytes, as: UTF8.self)))
}

private func runtimeDecodeByteArrayRange(
    _ arrRaw: Int,
    _ startIndex: Int,
    _ endIndex: Int,
    throwOnInvalidSequence: Bool,
    javaUTF8Semantics: Bool = true,
    outThrown: UnsafeMutablePointer<Int>?,
    caller: String
) -> Int {
    return runtimeThrowingBridge(outThrown) {
        guard let elements = runtimeByteArrayElements(from: arrRaw) else {
            fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: \(caller) received invalid byte array handle \(arrRaw)")
        }
        guard startIndex >= 0, endIndex >= startIndex, endIndex <= elements.count else {
            return runtimeByteArrayRangeError(
                startIndex: startIndex,
                endIndex: endIndex,
                size: elements.count,
                outThrown: outThrown
            )
        }
        let bytes = elements[startIndex..<endIndex].map { UInt8(truncatingIfNeeded: $0) }
        return runtimeDecodeUTF8Bytes(
            bytes,
            throwOnInvalidSequence: throwOnInvalidSequence,
            javaUTF8Semantics: javaUTF8Semantics,
            outThrown: outThrown
        )
    }
}

@_cdecl("__kk_bytearray_decodeToString")
public func __kk_bytearray_decodeToString(_ arrRaw: Int) -> Int {
    guard let elements = runtimeByteArrayElements(from: arrRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_bytearray_decodeToString received invalid byte array handle \(arrRaw)")
    }
    let bytes = elements.map { UInt8(truncatingIfNeeded: $0) }
    let decoded = runtimeDecodeJavaCharsetUTF8(bytes)
    return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(decoded))
}

@_cdecl("__kk_bytearray_decodeToString_range")
public func __kk_bytearray_decodeToString_range(
    _ arrRaw: Int,
    _ startIndex: Int,
    _ endIndex: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeDecodeByteArrayRange(
        arrRaw,
        startIndex,
        endIndex,
        throwOnInvalidSequence: false,
        outThrown: outThrown,
        caller: #function
    )
}

@_cdecl("__kk_bytearray_decodeToString_range_throw")
public func __kk_bytearray_decodeToString_range_throw(
    _ arrRaw: Int,
    _ startIndex: Int,
    _ endIndex: Int,
    _ throwOnInvalidSequence: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeDecodeByteArrayRange(
        arrRaw,
        startIndex,
        endIndex,
        throwOnInvalidSequence: throwOnInvalidSequence != 0,
        outThrown: outThrown,
        caller: #function
    )
}

@_cdecl("__kk_byteArray_toKString")
public func __kk_byteArray_toKString(
    _ arrRaw: Int,
    _ startIndex: Int,
    _ endIndex: Int,
    _ throwOnInvalidSequence: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeDecodeByteArrayRange(
        arrRaw,
        startIndex,
        endIndex,
        throwOnInvalidSequence: throwOnInvalidSequence != 0,
        javaUTF8Semantics: false,
        outThrown: outThrown,
        caller: #function
    )
}

// JDK Charset UTF-8 replacement consumes a well-formed three-byte surrogate
// encoding as one malformed sequence. Swift String(decoding:) replaces its
// individual bytes, so the ordinary JVM-style UTF-8 decode and explicit Java Charset boundaries
// share this decoder. Native CInterop toKString keeps its existing policy.
func runtimeDecodeJavaCharsetUTF8(_ bytes: [UInt8]) -> String {
    runtimeDecodeJavaUTF8(bytes, stopOnMalformed: false).decoded
}

private func runtimeDecodeJavaUTF8(
    _ bytes: [UInt8], stopOnMalformed: Bool
) -> (decoded: String, malformedLength: Int?) {
    // Valid UTF-8 needs no recovery scan. The validated decode keeps
    // an initial BOM as a String code unit (unlike a text-file decoder).
    if let valid = runtimeValidatedUTF8String(bytes) {
        return (valid, nil)
    }
    var units: [UInt16] = []
    var index = 0
    var malformedLength: Int?
    func recordMalformed(_ length: Int) -> Bool {
        if malformedLength == nil { malformedLength = length }
        return stopOnMalformed
    }
    func continuation(_ byte: UInt8) -> Bool { byte & 0xc0 == 0x80 }
    while index < bytes.count {
        let first = bytes[index]
        if first < 0x80 { units.append(UInt16(first)); index += 1; continue }
        let length = first >= 0xc2 && first <= 0xdf ? 2
            : first >= 0xe0 && first <= 0xef ? 3
            : first >= 0xf0 && first <= 0xf4 ? 4 : 0
        guard length != 0 else {
            if recordMalformed(1) { break }
            units.append(0xfffd); index += 1; continue
        }
        var consumed = 1
        var valid = true
        for offset in 1..<length {
            guard index + offset < bytes.count else { valid = false; break }
            let byte = bytes[index + offset]
            guard continuation(byte),
                  !(offset == 1 && first == 0xe0 && byte < 0xa0),
                  !(offset == 1 && first == 0xf0 && byte < 0x90),
                  !(offset == 1 && first == 0xf4 && byte > 0x8f) else { valid = false; break }
            consumed += 1
        }
        guard valid else {
            if recordMalformed(consumed) { break }
            units.append(0xfffd); index += consumed; continue
        }
        let masks: [UInt8] = [0, 0, 0x1f, 0x0f, 0x07]
        var scalar = UInt32(first & masks[length])
        for offset in 1..<length { scalar = (scalar << 6) | UInt32(bytes[index + offset] & 0x3f) }
        index += length
        if (0xd800...0xdfff).contains(scalar) {
            if recordMalformed(length) { break }
            units.append(0xfffd)
        } else if scalar < 0x10000 {
            units.append(UInt16(scalar))
        } else {
            units.append(UInt16(0xd800 + ((scalar - 0x10000) >> 10)))
            units.append(UInt16(0xdc00 + ((scalar - 0x10000) & 0x3ff)))
        }
    }
    return (String(decoding: units, as: UTF16.self), malformedLength)
}

@_cdecl("__kk_bytearray_decodeToString_charset")
public func __kk_bytearray_decodeToString_charset(_ arrRaw: Int, _ charsetId: Int) -> Int {
    guard let elements = runtimeByteArrayElements(from: arrRaw) else {
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_bytearray_decodeToString_charset received invalid byte array handle \(arrRaw)")
    }
    let bytes = elements.map { UInt8(truncatingIfNeeded: $0) }
    let decoded: String
    switch charsetId {
    case 0: // Charsets.UTF_8, JDK replacement grouping
        decoded = runtimeDecodeJavaCharsetUTF8(bytes)
    case 1: // Charsets.ISO_8859_1 (Latin-1)
        decoded = String(bytes.map { Character(Unicode.Scalar($0)) })
    case 2: // Charsets.US_ASCII
        decoded = String(bytes.map { $0 <= 127 ? Character(Unicode.Scalar($0)) : "\u{FFFD}" })
    case 3, 4, 5: // UTF-16, UTF-16BE, UTF-16LE
        var littleEndian = charsetId == 5
        var offset = 0
        if charsetId == 3, bytes.count >= 2 {
            if bytes[0] == 0xff, bytes[1] == 0xfe {
                littleEndian = true
                offset = 2
            } else if bytes[0] == 0xfe, bytes[1] == 0xff {
                offset = 2
            }
        }
        var units: [UInt16] = []
        func unit(at index: Int) -> UInt16 {
            let first = UInt16(bytes[index])
            let second = UInt16(bytes[index + 1])
            return littleEndian ? first | (second << 8) : (first << 8) | second
        }
        while offset + 1 < bytes.count {
            let first = unit(at: offset)
            offset += 2
            if (0xd800...0xdbff).contains(first) {
                guard offset + 1 < bytes.count else {
                    units.append(0xfffd)
                    offset = bytes.count
                    break
                }
                let second = unit(at: offset)
                offset += 2
                if (0xdc00...0xdfff).contains(second) {
                    units.append(contentsOf: [first, second])
                } else {
                    units.append(0xfffd)
                }
            } else {
                units.append((0xdc00...0xdfff).contains(first) ? 0xfffd : first)
            }
        }
        if offset < bytes.count { units.append(0xfffd) }
        decoded = String(decoding: units, as: UTF16.self)
    case 6, 7, 8: // UTF-32, UTF-32BE, UTF-32LE
        var littleEndian = charsetId == 8
        var offset = 0
        if bytes.count >= 4 {
            if charsetId != 8, bytes[0...3].elementsEqual([0, 0, 0xfe, 0xff]) {
                offset = 4
            } else if charsetId != 7, bytes[0...3].elementsEqual([0xff, 0xfe, 0, 0]) {
                littleEndian = true
                offset = 4
            }
        }
        var units: [UInt16] = []
        while offset + 3 < bytes.count {
            let part = bytes[offset...offset + 3]
            let ordered = littleEndian ? Array(part.reversed()) : Array(part)
            let scalar = ordered.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            // JDK UTF-32 preserves isolated surrogate code units. Build
            // Kotlin's lossless UTF-16 representation rather than passing
            // them through Swift's validating UTF-32 initializer.
            if scalar <= 0xFFFF {
                units.append(UInt16(scalar))
            } else if scalar <= 0x10FFFF {
                units.append(UInt16(0xD800 + ((scalar - 0x10000) >> 10)))
                units.append(UInt16(0xDC00 + ((scalar - 0x10000) & 0x3FF)))
            } else {
                units.append(0xFFFD)
            }
            offset += 4
        }
        if offset < bytes.count { units.append(0xfffd) }
        return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.fromUTF16CodeUnits(units))
    default:
        fatalError("KSwiftK panic [\(runtimePanicDiagnosticCode)]: __kk_bytearray_decodeToString_charset unsupported charset ID \(charsetId)")
    }
    return runtimeMakeStringRaw(KotlinStringSurrogateEncoding.encode(decoded))
}
