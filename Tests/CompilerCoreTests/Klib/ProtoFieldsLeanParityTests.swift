@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ProtoFieldsLeanParityTests {
    private struct LegacyEntry: Equatable {
        let field: UInt64
        let wire: UInt64
        let value: UInt64
        let payloadStart: Int
        let payloadLength: Int
    }

    private enum Outcome: Equatable {
        case success([LegacyEntry])
        case failure(KlibFormatError)
    }

    private enum LegacyScanner {
        static func scan(_ bytes: ArraySlice<UInt8>) -> Outcome {
            do {
                return .success(try scanEntries(bytes))
            } catch let error as KlibFormatError {
                return .failure(error)
            } catch {
                Issue.record("unexpected legacy error: \(error)")
                return .failure(.corruptProto("unexpected legacy error"))
            }
        }

        private static func scanEntries(_ bytes: ArraySlice<UInt8>) throws -> [LegacyEntry] {
            var entries: [LegacyEntry] = []
            var position = 0
            while position < bytes.count {
                let (tag, afterTag) = try readVarint(bytes, at: position)
                let field = tag >> 3
                let wire = tag & 7
                guard field > 0, field <= 0x1FFF_FFFF else {
                    throw KlibFormatError.corruptProto("invalid field tag \(tag)")
                }
                position = afterTag
                switch wire {
                case 0:
                    let (value, next) = try readVarint(bytes, at: position)
                    entries.append(LegacyEntry(
                        field: field, wire: wire, value: value,
                        payloadStart: position, payloadLength: next - position
                    ))
                    position = next
                case 1:
                    guard position + 8 <= bytes.count else {
                        throw KlibFormatError.corruptProto("truncated fixed64")
                    }
                    entries.append(LegacyEntry(
                        field: field, wire: wire, value: try readFixed(bytes, at: position, width: 8),
                        payloadStart: position, payloadLength: 8
                    ))
                    position += 8
                case 2:
                    let (rawLength, afterLength) = try readVarint(bytes, at: position)
                    guard let length = Int(exactly: rawLength) else {
                        throw KlibFormatError.corruptProto("length-delimited field is too large")
                    }
                    guard length <= bytes.count - afterLength else {
                        throw KlibFormatError.corruptProto("truncated length-delimited field")
                    }
                    entries.append(LegacyEntry(
                        field: field, wire: wire, value: 0,
                        payloadStart: afterLength, payloadLength: length
                    ))
                    position = afterLength + length
                case 5:
                    guard position + 4 <= bytes.count else {
                        throw KlibFormatError.corruptProto("truncated fixed32")
                    }
                    entries.append(LegacyEntry(
                        field: field, wire: wire, value: try readFixed(bytes, at: position, width: 4),
                        payloadStart: position, payloadLength: 4
                    ))
                    position += 4
                default:
                    throw KlibFormatError.corruptProto("unsupported wire type \(wire) on field \(field)")
                }
            }
            return entries
        }

        private static func byte(_ bytes: ArraySlice<UInt8>, at position: Int) -> UInt8 {
            bytes[bytes.startIndex + position]
        }

        private static func readVarint(_ bytes: ArraySlice<UInt8>, at start: Int) throws -> (UInt64, Int) {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            var position = start
            while position < bytes.count {
                let byte = byte(bytes, at: position)
                position += 1
                guard shift < 63 || byte & 0xFE == 0 else {
                    throw KlibFormatError.corruptProto("varint exceeds 64 bits")
                }
                result |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return (result, position) }
                shift += 7
                guard shift < 64 else {
                    throw KlibFormatError.corruptProto("varint exceeds 64 bits")
                }
            }
            throw KlibFormatError.corruptProto("truncated varint")
        }

        private static func readFixed(_ bytes: ArraySlice<UInt8>, at start: Int, width: Int) throws -> UInt64 {
            var value: UInt64 = 0
            for index in 0 ..< width {
                value |= UInt64(byte(bytes, at: start + index)) << UInt64(8 * index)
            }
            return value
        }
    }

    private func leanOutcome(_ bytes: [UInt8]) -> Outcome {
        guard let result = LeanParser.scanProtoFields(bytes[...]) else {
            Issue.record("Lean protobuf field scanner unavailable")
            return .failure(.corruptProto("Lean protobuf field scanner unavailable"))
        }
        switch result {
        case .success(let entries):
            return .success(entries.map {
                LegacyEntry(
                    field: $0.field, wire: $0.wire, value: $0.value,
                    payloadStart: $0.payloadStart, payloadLength: $0.payloadLength
                )
            })
        case .failure(let error):
            return .failure(error)
        }
    }

    private func varint(_ value: UInt64) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    private func field(_ field: UInt64, wire: UInt64, payload: [UInt8]) -> [UInt8] {
        varint((field << 3) | wire) + payload
    }

    private func compare(_ bytes: [UInt8], _ sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        #expect(
            leanOutcome(bytes) == LegacyScanner.scan(bytes[...]),
            Comment(rawValue: bytes.map { String(format: "%02X", $0) }.joined(separator: " ")),
            sourceLocation: sourceLocation
        )
    }

    @Test
    func matchesLegacyAcrossWireTypesAndRepeatedFields() {
        var message = field(1, wire: 0, payload: varint(150))
        message += field(2, wire: 1, payload: [0x01, 0, 0, 0, 0x02, 0, 0, 0])
        message += field(3, wire: 2, payload: varint(2) + [0x68, 0x69])
        message += field(4, wire: 5, payload: [0x78, 0x56, 0x34, 0x12])
        message += field(1, wire: 0, payload: varint(151))
        message += field(3, wire: 2, payload: varint(0))
        compare(message)
        compare(field(0x1FFF_FFFF, wire: 0, payload: [0]))
        compare(field(0x2000_0000, wire: 0, payload: [0]))
    }

    @Test
    func matchesLegacyOnMalformedBoundaries() {
        let cases: [[UInt8]] = [
            [],
            [0x00, 0x01],
            [0x0B], [0x0C], [0x0E], [0x0F],
            [0x08], [0x08, 0x80],
            [0x08] + Array(repeating: 0xFF, count: 9) + [0x02],
            [0x11] + Array(repeating: 0, count: 7),
            [0x12], [0x12, 0x80], [0x12, 0x05, 0x68],
            [0x12] + Array(repeating: 0xFF, count: 9) + [0x01],
            [0x12, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F],
            [0x1D, 0x78, 0x56, 0x34],
            [0x80, 0x80, 0x80, 0x80, 0x10, 0x00],
        ]
        for bytes in cases { compare(bytes) }
    }

    @Test
    func matchesLegacyAcrossDeterministicMutations() {
        let valid = field(1, wire: 0, payload: varint(300))
            + field(2, wire: 2, payload: varint(4) + [0x08, 0x01, 0x10, 0x02])
            + field(5, wire: 5, payload: [0xEF, 0xCD, 0xAB, 0x89])
        for truncation in 0 ... valid.count {
            compare(Array(valid.prefix(truncation)))
        }
        var state: UInt64 = 0x2F6E_2B1D_5A41_0000
        func nextByte() -> UInt8 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return UInt8((state >> 32) & 0xFF)
        }
        for length in 0 ... 40 {
            for _ in 0 ..< 8 {
                compare((0 ..< length).map { _ in nextByte() })
            }
        }
    }

    @Test
    func productReaderPreservesFieldOrderAndByteRanges() throws {
        let message = field(1, wire: 2, payload: varint(2) + [0xAA, 0xBB])
            + field(1, wire: 0, payload: varint(7))
            + field(1, wire: 2, payload: varint(1) + [0xCC])
        let proto = try ProtoFields(message)
        let values = proto.wireValues(1)
        #expect(values.count == 3)
        guard case .bytes(let first) = values[0],
              case .varint(let scalar) = values[1],
              case .bytes(let second) = values[2] else {
            Issue.record("unexpected wire values: \(values)")
            return
        }
        #expect(Array(first) == [0xAA, 0xBB])
        #expect(scalar == 7)
        #expect(Array(second) == [0xCC])
    }
}
