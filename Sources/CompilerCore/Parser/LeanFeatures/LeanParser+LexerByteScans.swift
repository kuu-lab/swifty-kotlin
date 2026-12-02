import Foundation

struct LeanLexerByteSlice {
    let count: UInt8
    let first: UInt8
    let second: UInt8
    let third: UInt8
    let fourth: UInt8
    let fifth: UInt8

    static let empty = LeanLexerByteSlice(count: 0, first: 0, second: 0, third: 0, fourth: 0, fifth: 0)
}

enum LeanByteScanResult<Value> {
    case success(Value)
    case invalidInput
    case unavailable
}

extension LeanParser {
    private typealias ScanUnicodeEscape = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64
    private typealias ScanUTF8Scalar = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64

    private static let scanUnicodeEscapeEntry = featureSymbol(
        "kswiftk_lean_parser_scan_unicode_escape", as: ScanUnicodeEscape.self
    )
    private static let scanUTF8ScalarEntry = featureSymbol(
        "kswiftk_lean_parser_scan_utf8_scalar", as: ScanUTF8Scalar.self
    )

    static func scanUnicodeEscape(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let scan = scanUnicodeEscapeEntry else { return decodeUnicodeEscapeScanResult(nil) }
        let result = scan(input.count, input.first, input.second, input.third, input.fourth, input.fifth)
        return decodeUnicodeEscapeScanResult(result)
    }

    static func decodeUnicodeEscapeScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard length == 5 else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }

    static func scanUTF8Scalar(_ input: LeanLexerByteSlice) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let scan = scanUTF8ScalarEntry else { return decodeUTF8ScalarScanResult(nil) }
        let result = scan(input.count, input.first, input.second, input.third, input.fourth, input.fifth)
        return decodeUTF8ScalarScanResult(result)
    }

    static func decodeUTF8ScalarScanResult(
        _ result: UInt64?
    ) -> LeanByteScanResult<(scalar: UInt32, length: Int)> {
        guard let result, result != UInt64.max else { return .unavailable }
        guard result != 0 else { return .invalidInput }
        let length = Int(result & 7)
        guard (1 ... 4).contains(length) else { return .unavailable }
        return .success((scalar: UInt32(result >> 3), length: length))
    }
}
