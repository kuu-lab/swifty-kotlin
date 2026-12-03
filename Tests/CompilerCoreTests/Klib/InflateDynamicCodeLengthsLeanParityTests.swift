@testable import CompilerCore
import Testing

@Suite
struct InflateDynamicCodeLengthsLeanParityTests {
    private typealias Expansion = LeanParser.KlibDynamicCodeLengthExpansion

    private static func expanded(
        target: Int,
        position: Int,
        previous: Int,
        symbol: Int,
        extra: Int
    ) throws -> Expansion {
        try #require(LeanParser.klibDynamicCodeLengthExpansion(
            targetCount: target,
            position: position,
            previousLength: previous,
            symbol: symbol,
            extraBits: extra
        ))
    }

    private static func legacyExpanded(
        target: Int,
        position: Int,
        previous: Int,
        symbol: Int,
        extra: Int
    ) -> Expansion {
        switch symbol {
        case 0 ... 15:
            return .success([symbol])
        case 16:
            guard position > 0 else { return .repeatWithNoPreviousLength }
            let count = extra + 3
            guard position + count <= target else { return .repeatOverflow }
            return .success(Array(repeating: previous, count: count))
        case 17:
            let count = extra + 3
            guard position + count <= target else { return .zeroOverflow }
            return .success(Array(repeating: 0, count: count))
        case 18:
            let count = extra + 11
            guard position + count <= target else { return .zeroOverflow }
            return .success(Array(repeating: 0, count: count))
        default:
            return .invalidSymbol(symbol)
        }
    }

    @Test
    func repeatTokensMatchLegacyAtBoundaries() throws {
        #expect(try Self.expanded(target: 10, position: 0, previous: 0, symbol: 16, extra: 0)
            == .repeatWithNoPreviousLength)
        #expect(try Self.expanded(target: 5, position: 2, previous: 4, symbol: 16, extra: 0)
            == .success([4, 4, 4]))
        #expect(try Self.expanded(target: 5, position: 2, previous: 4, symbol: 16, extra: 1)
            == .repeatOverflow)
        #expect(try Self.expanded(target: 5, position: 2, previous: 4, symbol: 17, extra: 0)
            == .success([0, 0, 0]))
        #expect(try Self.expanded(target: 5, position: 2, previous: 4, symbol: 17, extra: 1)
            == .zeroOverflow)
        #expect(try Self.expanded(target: 13, position: 2, previous: 4, symbol: 18, extra: 0)
            == .success(Array(repeating: 0, count: 11)))
        #expect(try Self.expanded(target: 13, position: 2, previous: 4, symbol: 18, extra: 1)
            == .zeroOverflow)
        #expect(try Self.expanded(target: 20, position: 1, previous: 0, symbol: 19, extra: 0)
            == .invalidSymbol(19))
    }

    @Test
    func matchesLegacyAcrossTokenAndBoundaryMatrix() throws {
        var random = UInt64(4959)
        func next(_ upper: Int) -> Int {
            random = random &* 6_364_136_223_846_793_005 &+ 1
            return Int((random >> 32) % UInt64(upper))
        }
        for target in [1, 2, 5, 19, 140, 286, 316] {
            for _ in 0 ..< 120 {
                let position = next(target)
                let previous = next(16)
                let symbol = next(20)
                let extra = next(128)
                let actual = try Self.expanded(
                    target: target, position: position, previous: previous, symbol: symbol, extra: extra
                )
                let expected = Self.legacyExpanded(
                    target: target, position: position, previous: previous, symbol: symbol, extra: extra
                )
                #expect(actual == expected, "target=\(target) position=\(position) previous=\(previous) symbol=\(symbol) extra=\(extra)")
            }
        }
    }

    private struct TestBitReader {
        let bytes: ArraySlice<UInt8>
        var index: ArraySlice<UInt8>.Index
        var bitBuffer: UInt64 = 0
        var bitCount = 0

        init(bytes: ArraySlice<UInt8>) {
            self.bytes = bytes
            index = bytes.startIndex
        }

        mutating func bits(_ count: Int) throws -> Int {
            while bitCount < count {
                guard index < bytes.endIndex else {
                    throw KlibFormatError.corruptDeflateStream("unexpected end of input")
                }
                bitBuffer |= UInt64(bytes[index]) << bitCount
                index = bytes.index(after: index)
                bitCount += 8
            }
            let value = Int(bitBuffer & ((1 << UInt64(count)) - 1))
            bitBuffer >>= count
            bitCount -= count
            return value
        }
    }

    private static func decodeHuffman(
        table: Inflater.HuffmanTable,
        reader: inout TestBitReader
    ) throws -> Int {
        var code = 0
        var first = 0
        var index = 0
        for length in 1 ... table.maxLength {
            code |= try reader.bits(1)
            let count = table.counts[length]
            if code >= first && code - first < count {
                return table.symbols[index + code - first]
            }
            index += count
            first = (first + count) << 1
            code <<= 1
        }
        throw KlibFormatError.corruptDeflateStream("no matching Huffman code")
    }

    private static let dynamicCompressed: [UInt8] = [
        0x05, 0xC1, 0x01, 0x01, 0x00, 0x00, 0x08, 0xC3, 0xA0, 0xAC, 0xEC, 0xF6, 0xCF, 0x20,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x55,
        0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x55, 0x6D, 0xDB, 0xB6,
        0x6D, 0xDB, 0xB6, 0x6D, 0xDB, 0xB6, 0xED, 0xEE, 0xEE, 0x01,
    ]

    @Test
    func existingDynamicBlockTokenExpansionMatchesLegacy() throws {
        var reader = TestBitReader(bytes: Self.dynamicCompressed[...])
        _ = try reader.bits(1)
        #expect(try reader.bits(2) == 2)
        let literalCount = try reader.bits(5) + 257
        let distanceCount = try reader.bits(5) + 1
        let codeLengthCount = try reader.bits(4) + 4
        let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
        var codeLengthLengths = [Int](repeating: 0, count: 19)
        for index in 0 ..< codeLengthCount {
            codeLengthLengths[order[index]] = try reader.bits(3)
        }
        let table = try Inflater.HuffmanTable(codeLengths: codeLengthLengths)
        let target = literalCount + distanceCount
        var legacyLengths: [Int] = []
        var leanLengths: [Int] = []
        while legacyLengths.count < target {
            let symbol = try Self.decodeHuffman(table: table, reader: &reader)
            let extra: Int
            switch symbol {
            case 16: extra = try reader.bits(2)
            case 17: extra = try reader.bits(3)
            case 18: extra = try reader.bits(7)
            default: extra = 0
            }
            let legacy = Self.legacyExpanded(
                target: target,
                position: legacyLengths.count,
                previous: legacyLengths.last ?? 0,
                symbol: symbol,
                extra: extra
            )
            let actual = try Self.expanded(
                target: target,
                position: leanLengths.count,
                previous: leanLengths.last ?? 0,
                symbol: symbol,
                extra: extra
            )
            #expect(actual == legacy, "dynamic block token symbol=\(symbol) extra=\(extra)")
            guard case .success(let legacyAppended) = legacy,
                  case .success(let actualAppended) = actual else {
                Issue.record("valid dynamic block token expansion failed")
                return
            }
            legacyLengths.append(contentsOf: legacyAppended)
            leanLengths.append(contentsOf: actualAppended)
        }
        #expect(leanLengths == legacyLengths)
        #expect(leanLengths.count == target)
    }

    @Test
    func existingDynamicBlockStillInflates() throws {
        let expected = String(repeating: "a", count: 100) + String(repeating: "b", count: 50)
            + String(repeating: "c", count: 25) + "dddd"
        let output = try Inflater.inflate(Self.dynamicCompressed[...])
        #expect(String(decoding: output, as: UTF8.self) == expected)
    }

    private struct BitWriter {
        private(set) var bytes: [UInt8] = []
        private var current: UInt8 = 0
        private var used = 0

        mutating func write(_ value: Int, count: Int) {
            for shift in 0 ..< count {
                if value & (1 << shift) != 0 {
                    current |= 1 << used
                }
                used += 1
                if used == 8 {
                    bytes.append(current)
                    current = 0
                    used = 0
                }
            }
        }

        mutating func finish() -> [UInt8] {
            if used != 0 {
                bytes.append(current)
                current = 0
                used = 0
            }
            return bytes
        }
    }

    @Test
    func dynamicBlockBeginningWithRepeatIsRejected() {
        var writer = BitWriter()
        writer.write(1, count: 1) // final block
        writer.write(2, count: 2) // dynamic Huffman block
        writer.write(0, count: 5) // 257 literal lengths
        writer.write(0, count: 5) // one distance length
        writer.write(0, count: 4) // four code-length-code lengths
        writer.write(1, count: 3) // symbol 16 has a one-bit code
        writer.write(0, count: 3) // symbol 17
        writer.write(0, count: 3) // symbol 18
        writer.write(1, count: 3) // symbol 0 has a one-bit code
        writer.write(1, count: 1) // canonical code 1: symbol 16
        let bytes = writer.finish()
        #expect(throws: KlibFormatError.corruptDeflateStream("repeat with no previous length")) {
            try Inflater.inflate(bytes[...])
        }
    }
}
