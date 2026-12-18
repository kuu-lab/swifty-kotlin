@testable import CompilerCore
import Testing

@Suite
struct KlibIdSignatureLeanParityTests {
    private func varint(_ value: UInt64) -> [UInt8] {
        guard value >= 0x80 else { return [UInt8(value)] }
        return [UInt8(value & 0x7F) | 0x80] + varint(value >> 7)
    }

    private func scalar(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        varint(field << 3) + varint(value)
    }

    private func message(_ field: UInt64, _ bytes: [UInt8]) -> [UInt8] {
        varint(field << 3 | 2) + varint(UInt64(bytes.count)) + bytes
    }

    private func fixed64(_ field: UInt64, _ value: UInt64) -> [UInt8] {
        varint(field << 3 | 1) + (0 ..< 8).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private func decode(_ bytes: [UInt8]) throws -> KlibIdSignature {
        try KlibIrDecoding.idSignature(ProtoFields(bytes))
    }

    @Test
    func selectsEveryVariantInFieldPriorityAcrossWireOrders() throws {
        let pair = scalar(1, 8) + scalar(2, 9)
        let arms: [(bytes: [UInt8], value: KlibIdSignature)] = [
            (message(1, []), .common(packageFqName: [], declarationFqName: [], memberId: nil, flags: 0, debugInfo: nil)),
            (message(2, pair), .fileLocal(container: 8, localId: 9)),
            (message(3, pair + scalar(3, 10)), .accessor(propertySignature: 8, name: 9, hashId: 10, flags: 0, debugInfo: nil)),
            (scalar(4, 0x1_FFFF_FFFF), .scopedLocal(-1)),
            (message(5, pair), .composite(container: 8, inner: 9)),
            (message(6, message(1, [8, 9])), .local(fqName: [8, 9], hash: nil)),
            (message(7, []), .file),
        ]
        for (index, earlier) in arms.enumerated() {
            #expect(try decode(earlier.bytes) == earlier.value)
            for later in arms.dropFirst(index + 1) {
                #expect(try decode(earlier.bytes + later.bytes) == earlier.value)
                #expect(try decode(later.bytes + earlier.bytes) == earlier.value)
            }
        }
    }

    @Test
    func selectsModernMemberIDAndPreservesScalarDefaultsAndSignedBits() throws {
        let names = scalar(1, 3) + message(1, [4, 5]) + scalar(2, 6)
        let legacy = scalar(3, UInt64.max - 1)
        let modern = fixed64(6, UInt64.max)
        let cases: [(bytes: [UInt8], memberId: Int64?, flags: Int64, debugInfo: Int32?)] = [
            ([], nil, 0, nil),
            (legacy, -2, 0, nil),
            (modern, -1, 0, nil),
            (legacy + modern, -1, 0, nil),
            (modern + legacy, -1, 0, nil),
            (legacy + fixed64(6, 0), 0, 0, nil),
            (modern + scalar(6, 1) + legacy, -2, 0, nil),
            (legacy + message(3, [0x80]), nil, 0, nil),
            (scalar(4, UInt64.max) + scalar(5, 0x1_FFFF_FFFF), nil, -1, -1),
            (scalar(4, 7) + fixed64(4, 6) + message(5, [0x80]), nil, 0, nil),
        ]
        for entry in cases {
            let expected = KlibIdSignature.common(
                packageFqName: [3, 4, 5], declarationFqName: [6], memberId: entry.memberId,
                flags: entry.flags, debugInfo: entry.debugInfo
            )
            #expect(try decode(message(1, names + entry.bytes + message(100, [0x80]))) == expected)
        }
        let accessor = scalar(1, 8) + scalar(2, 9) + scalar(3, UInt64.max)
        let accessorWithFlags = accessor + scalar(4, 15) + scalar(5, 0)
        #expect(try decode(message(3, accessorWithFlags)) == .accessor(
            propertySignature: 8, name: 9, hashId: -1, flags: 15, debugInfo: 0
        ))
        #expect(try decode(message(6, scalar(2, UInt64.max))) == .local(fqName: [], hash: -1))
    }

    @Test
    func onlyOpensTheSelectedLastOccurrenceAndPreservesFileFallback() throws {
        let scoped = scalar(4, 8)
        #expect(try decode(message(1, [0x80]) + scalar(1, 1) + scoped) == .scopedLocal(8))
        #expect(try decode(message(1, [0x80]) + message(1, []) + scoped) == .common(
            packageFqName: [], declarationFqName: [], memberId: nil, flags: 0, debugInfo: nil
        ))
        #expect(try decode(scoped + message(5, [0x80]) + message(7, [0x80])) == .scopedLocal(8))
        #expect(try decode(scoped + message(4, [0x80]) + scalar(7, 1)) == .file)
        #expect(try decode(message(7, [0x80]) + fixed64(7, 0)) == .file)
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            _ = try decode(scalar(7, 1) + message(7, [0x80]))
        }
        #expect(throws: KlibFormatError.corruptProto("IdSignature has no id_sig set")) {
            _ = try decode(scalar(1, 1) + message(4, [0x80]) + message(100, [0x80]))
        }
    }

    @Test
    func preservesWirePackedListAndRequiredFieldErrorOrder() {
        #expect(throws: KlibFormatError.corruptProto("unsupported wire type 3 on field 9")) {
            _ = try decode(message(1, [0x80]) + [0x4B])
        }
        #expect(throws: KlibFormatError.corruptProto("invalid field tag 0")) {
            _ = try decode(message(1, message(1, [0x80]) + [0]) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("field 1 is not a varint list")) {
            _ = try decode(message(1, message(2, [0x80]) + fixed64(1, 0)) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("truncated varint")) {
            _ = try decode(message(1, message(1, [0x80]) + fixed64(2, 0)) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field private_sig.container")) {
            _ = try decode(message(3, [0x80]) + message(2, []))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field accessor_sig.name")) {
            _ = try decode(message(3, scalar(1, 0) + fixed64(2, 0)) + scalar(4, 8))
        }
        #expect(throws: KlibFormatError.corruptProto("missing required field composite_sig.inner_sig")) {
            _ = try decode(message(5, scalar(1, 0)) + message(6, [0x80]))
        }
    }
}
