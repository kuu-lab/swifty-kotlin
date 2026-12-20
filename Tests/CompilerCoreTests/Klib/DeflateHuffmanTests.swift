@testable import CompilerCore
import Testing

@Suite
struct DeflateHuffmanTests {
    private struct LegacyTable {
        let counts: [Int]
        let symbols: [Int]
        let maxLength: Int
        let prefixLength: Int
        let prefixes: [Int]

        init(_ lengths: [Int]) throws {
            var counts = [Int](repeating: 0, count: 16)
            var maxLength = 0
            for length in lengths {
                guard (0 ... 15).contains(length) else {
                    throw KlibFormatError.corruptDeflateStream("invalid code length \(length)")
                }
                counts[length] += 1
                maxLength = max(maxLength, length)
            }
            self.counts = counts
            self.maxLength = maxLength
            var offsets = [Int](repeating: 0, count: 16)
            for length in 2 ..< 16 {
                offsets[length] = offsets[length - 1] + counts[length - 1]
            }
            var symbols = [Int](repeating: 0, count: lengths.count)
            for (symbol, length) in lengths.enumerated() where length != 0 {
                symbols[offsets[length]] = symbol
                offsets[length] += 1
            }
            self.symbols = symbols
            prefixLength = min(maxLength, 8)
            prefixes = Self.makePrefixes(counts: counts, symbols: symbols, length: prefixLength)
        }

        private static func makePrefixes(counts: [Int], symbols: [Int], length: Int) -> [Int] {
            guard length > 0 else { return [] }
            var prefixes = [Int](repeating: 0, count: 1 << length)
            var first = 0
            var offset = 0
            for width in 1 ... length {
                let count = counts[width]
                guard first + count <= 1 << width else { return [] }
                for index in 0 ..< count {
                    var code = first + index
                    var slot = 0
                    for _ in 0 ..< width {
                        slot = (slot << 1) | (code & 1)
                        code >>= 1
                    }
                    while slot < prefixes.count {
                        prefixes[slot] = (symbols[offset + index] << 4) | width
                        slot += 1 << width
                    }
                }
                first = (first + count) << 1
                offset += count
            }
            return prefixes
        }
    }

    private static func compare(_ lengths: [Int]) {
        let legacy = Result { try LegacyTable(lengths) }
        let migrated = Result { try Inflater.HuffmanTable(codeLengths: lengths) }
        switch (legacy, migrated) {
        case (.success(let expected), .success(let actual)):
            #expect(actual.counts == expected.counts, "lengths: \(lengths)")
            #expect(actual.symbols == expected.symbols, "lengths: \(lengths)")
            #expect(actual.maxLength == expected.maxLength, "lengths: \(lengths)")
            #expect(actual.prefixLength == expected.prefixLength, "lengths: \(lengths)")
            #expect(actual.prefixes == expected.prefixes, "lengths: \(lengths)")
        case (.failure(let expected), .failure(let actual)):
            #expect(actual as? KlibFormatError == expected as? KlibFormatError, "lengths: \(lengths)")
        default:
            Issue.record("different table construction results for lengths: \(lengths)")
        }
    }

    @Test
    func tableMatchesLegacySwift() {
        let fixedLiteral = Array(repeating: 8, count: 144) + Array(repeating: 9, count: 112)
            + Array(repeating: 7, count: 24) + Array(repeating: 8, count: 8)
        let fixedDistance = Array(repeating: 5, count: 30)
        let firstOverflowBeyondPrefix = [1] + Array(repeating: 9, count: 257)
        let completeThroughDepth15 = Array(1 ... 15) + [15]
        for lengths in [
            fixedLiteral, fixedDistance, firstOverflowBeyondPrefix, completeThroughDepth15,
            [0, 15], [0, -1, 16], [0, 16, -1], [Int.min, Int.max], [Int.max, Int.min],
        ] {
            Self.compare(lengths)
        }
        var inputs = [[Int]()]
        for _ in 0 ..< 4 {
            for lengths in inputs { Self.compare(lengths) }
            inputs = inputs.flatMap { lengths in (0 ... 4).map { lengths + [$0] } }
        }
        for lengths in inputs { Self.compare(lengths) }

        var random = UInt64(4876)
        for size in 1 ... 288 {
            let lengths = (0 ..< size).map { _ in
                random = random &* 6_364_136_223_846_793_005 &+ 1
                return Int((random >> 32) & 15)
            }
            Self.compare(lengths)
        }
    }

    @Test
    func typedHuffmanScanClipsWritesAndPreservesFailureContract() throws {
        typealias Invoke = @convention(c) (
            UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int
        ) -> UInt64
        let invoke = try #require(LeanParser.featureSymbol("kswiftk_typed_invoke", as: Invoke.self))
        let lengths = [Int](repeating: 8, count: 144) + [Int](repeating: 9, count: 112)
            + [Int](repeating: 7, count: 24) + [Int](repeating: 8, count: 8)
        let input = DeflateHuffmanInput(words: lengths.map(UInt64.init)).encodeInvocationWords()
        let expected = try #require(LeanParser.deflateHuffman(lengths, outputCapacity: 562))
        let filler: UInt64 = 0xBADC0FFEE
        #expect(expected.count == 562)

        func run(input: [UInt64], capacity: Int) -> (written: UInt64, output: [UInt64]) {
            var output = [UInt64](repeating: filler, count: capacity + 3)
            let written = input.withUnsafeBufferPointer { input in
                output.withUnsafeMutableBufferPointer { output in
                    invoke(input.baseAddress, input.count, output.baseAddress, capacity)
                }
            }
            return (written, output)
        }

        for capacity in [0, 1, 128, expected.count - 1, expected.count, expected.count + 1] {
            let result = run(input: input, capacity: capacity)
            #expect(result.written == (capacity < expected.count ? UInt64.max : UInt64(expected.count)))
            let available = min(capacity, expected.count)
            #expect(result.output.prefix(available).elementsEqual(expected.prefix(available)))
            #expect(result.output.dropFirst(available).allSatisfy { $0 == filler })
        }

        let malformed = run(input: Array(input.dropLast()), capacity: 8)
        #expect(malformed.written == UInt64.max)
        #expect(malformed.output.allSatisfy { $0 == filler })
    }

    @Test
    func emptyDistanceAndMissingCodePreserveLegacyBehavior() throws {
        let emptyDistance: [UInt8] = [0x05, 0xC0, 0x01, 0x05, 0, 0, 0, 0, 0xA0, 0xFF, 0xAF, 0x03]
        let missingCode = Array(emptyDistance.dropLast()) + [0x13]
        let backReference: [UInt8] = [0x0D, 0xC0, 0x01, 0x05, 0, 0, 0, 0, 0xA0, 0xFF, 0xAF, 0x4B]
        #expect(try Inflater.inflate(emptyDistance[...]).isEmpty)
        #expect(throws: KlibFormatError.corruptDeflateStream("no matching Huffman code")) {
            try Inflater.inflate(missingCode[...])
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("empty Huffman table")) {
            try Inflater.inflate(backReference[...])
        }
    }

    @Test
    func emptyUnmatchedAndTruncatedRemainDistinct() throws {
        let empty = try Inflater.HuffmanTable(codeLengths: [0, 0])
        let incomplete = try Inflater.HuffmanTable(codeLengths: [0, 1, 15])
        let longest = try Inflater.HuffmanTable(codeLengths: [15])
        let oversubscribed = try Inflater.HuffmanTable(codeLengths: [1, 1, 1])
        #expect(throws: KlibFormatError.corruptDeflateStream("empty Huffman table")) {
            _ = try decode(empty, bytes: [], startBit: 0)
        }
        #expect(try decode(incomplete, bytes: [0], startBit: 7) == 1)
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try decode(incomplete, bytes: [0x80], startBit: 7)
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("no matching Huffman code")) {
            _ = try decode(longest, bytes: [0xFF, 0xFF], startBit: 1)
        }
        #expect(throws: KlibFormatError.corruptDeflateStream("unexpected end of input")) {
            _ = try decode(longest, bytes: [], startBit: 0)
        }
        #expect(oversubscribed.prefixes.isEmpty)
        #expect(try decode(oversubscribed, bytes: [1], startBit: 0) == 1)
    }

    private func decode(_ table: Inflater.HuffmanTable, bytes: [UInt8], startBit: Int) throws -> Int {
        var reader = Inflater.BitReader(bytes: bytes[...])
        _ = try reader.bits(startBit)
        return try table.decode(reader: &reader)
    }
}
