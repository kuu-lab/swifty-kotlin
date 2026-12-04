import Foundation

extension LeanParser {
    private typealias AndroidXMLEscape = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<UInt8>?

    private static let androidXMLEscapeEntry = featureSymbol(
        "kswiftk_lean_parser_android_xml_escape", as: AndroidXMLEscape.self
    )

    static func escapeAndroidXML(_ value: String) -> String? {
        guard let escape = androidXMLEscapeEntry else { return nil }
        var value = value
        return value.withUTF8 { bytes in
            var count = 0
            guard let escaped = escape(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(escaped) }
            return String(validating: UnsafeBufferPointer(start: escaped, count: count), as: UTF8.self)
        }
    }
}
