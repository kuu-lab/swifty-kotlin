extension LeanParser {
    enum DeflateHuffmanDecode {
        case symbol(index: Int, width: Int)
        case empty
        case noMatch(width: Int)
        case truncated(width: Int)
    }

    private typealias ScanDeflateHuffman = @convention(c) (UnsafePointer<Int>, UInt64, UInt8, UInt8) -> UInt64

    private static let scanDeflateHuffman = featureSymbol(
        "kswiftk_lean_parser_deflate_huffman_decode", as: ScanDeflateHuffman.self
    )

    static func decodeDeflateHuffman(
        counts: [Int], word: UInt64, available: Int, maxLength: Int
    ) -> DeflateHuffmanDecode? {
        guard let scanDeflateHuffman else { return nil }
        let result = counts.withUnsafeBufferPointer {
            scanDeflateHuffman($0.baseAddress!, word, UInt8(available), UInt8(maxLength))
        }
        guard result != UInt64.max else { return nil }
        let width = Int((result >> 2) & 15)
        let index = Int(result >> 6)
        switch result & 3 {
        case 0 where width > 0 && width <= available:
            return .symbol(index: index, width: width)
        case 1 where result == 1 && maxLength == 0:
            return .empty
        case 2 where index == 0 && width == maxLength && width <= available:
            return .noMatch(width: width)
        case 3 where index == 0 && width == available && width < maxLength:
            return .truncated(width: width)
        default:
            return nil
        }
    }
}
