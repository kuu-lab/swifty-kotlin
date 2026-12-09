import Foundation

extension LeanParser {
    private typealias DeclarationIdentifierSpans = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeMutablePointer<Int>?

    private static let declarationIdentifierSpans = featureSymbol(
        "kswiftk_lean_parser_declaration_identifier_spans", as: DeclarationIdentifierSpans.self
    )

    static func declarationIdentifiers(in data: Data) -> Set<String>? {
        guard let declarationIdentifierSpans else { return nil }
        return data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            let bytes = buffer.bindMemory(to: UInt8.self)
            var count = 0
            guard let spans = declarationIdentifierSpans(bytes.baseAddress, bytes.count, &count) else { return nil }
            defer { free(spans) }
            guard 0 <= count, count <= bytes.count else { return nil }

            var result = Set<String>()
            for index in 0 ..< count {
                let start = spans[2 * index]
                let end = spans[2 * index + 1]
                guard 0 <= start, start <= end, end <= bytes.count else { return nil }
                result.insert(String(decoding: bytes[start ..< end], as: UTF8.self))
            }
            return result
        }
    }
}
