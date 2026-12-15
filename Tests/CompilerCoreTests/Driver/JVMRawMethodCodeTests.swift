import Foundation
import Testing
@testable import CompilerCore

struct JVMRawMethodCodeTests {
    private func u2(_ word: UInt16) -> [UInt8] {
        [UInt8(word >> 8), UInt8(truncatingIfNeeded: word)]
    }

    private func u4(_ word: UInt32) -> [UInt8] {
        u2(UInt16(word >> 16)) + u2(UInt16(truncatingIfNeeded: word))
    }

    private func attribute(_ name: UInt16, _ payload: [UInt8]) -> [UInt8] {
        u2(name) + u4(UInt32(payload.count)) + payload
    }

    private func method(_ name: UInt16, attributes: [[UInt8]]) -> [UInt8] {
        u2(9) + u2(name) + u2(6) + u2(UInt16(attributes.count)) + attributes.flatMap { $0 }
    }

    private func codePayload(
        _ code: [UInt8], exception: [UInt16] = [], attributes: [[UInt8]] = []
    ) -> [UInt8] {
        var bytes = u2(0xFEDC) + u2(0xABCD) + u4(UInt32(code.count))
        bytes += code
        bytes += u2(exception.isEmpty ? 0 : 1) + exception.flatMap(u2)
        bytes += u2(UInt16(attributes.count)) + attributes.flatMap { $0 }
        return bytes
    }

    private func utf8(_ text: String) -> [UInt8] {
        [1] + u2(UInt16(text.utf8.count)) + Array(text.utf8)
    }

    @Test func methodLayoutSkipsUnknownAttributesAndUsesLastCode() throws {
        let bytes: [UInt8] = [0xFF] + method(0xFEDC, attributes: [
            attribute(7, [1]), attribute(0xFFFF, [2, 3]), attribute(11, []),
        ]) + [0xFF]
        let layout = try #require(LeanParser.scanJVMRawMethod(bytes, at: 1, codeNameIndices: [7, 11]))
        #expect(layout.access == 9)
        #expect(layout.nameIndex == 0xFEDC)
        #expect(layout.descriptorIndex == 6)
        #expect(layout.attributes.map(\.nameIndex) == [7, 0xFFFF, 11])
        #expect(layout.attributes.map(\.payload) == [15..<16, 22..<24, 30..<30])
        #expect(layout.code == 30..<30)
        #expect(layout.end == 30)
        #expect(LeanParser.scanJVMRawMethod(bytes, at: 1, codeNameIndices: [])?.code == nil)
        for end in 0..<layout.end {
            #expect(LeanParser.scanJVMRawMethod(Array(bytes.prefix(end)), at: 1, codeNameIndices: [7, 11]) == nil)
        }
    }

    @Test func codePreservesExceptionEntriesAndLastStackMap() throws {
        let poolBytes = u2(4) + utf8("Opaque") + utf8("StackMapTable") + utf8("StackMapTable")
        let pool = try JVMRawConstantPool.parse(poolBytes, at: 0).pool
        let payload = codePayload([0x00, 0xB1], exception: [0x0102, 0xFEDC, 0xABCD, 0x8101], attributes: [
            attribute(2, [0, 1, 64, 5]),
            attribute(0xFFFF, [0, 3, 0xFF]),
            attribute(3, [0, 0]),
            attribute(1, []),
        ])
        let bytes: [UInt8] = [0xFF, 0xFF] + payload + [0xFF, 0xFF]
        let parsed = try JVMRawCode.parse(bytes, at: 2, size: payload.count, pool: pool)
        #expect(parsed.maxStack == 0xFEDC)
        #expect(parsed.maxLocals == 0xABCD)
        #expect(parsed.code == [0x00, 0xB1])
        let row = try #require(parsed.exceptions.first)
        #expect(parsed.exceptions.count == 1)
        #expect([row.start, row.end, row.handler, row.type] == [0x0102, 0xFEDC, 0xABCD, 0x8101])
        #expect(parsed.stackMapTable == Data([0, 0]))
        let withPadding = try JVMRawCode.parse(bytes, at: 2, size: payload.count + 2, pool: pool)
        #expect(withPadding.stackMapTable == parsed.stackMapTable)
        for size in 0..<payload.count {
            #expect(throws: JVMRawCode.Invalid.self) {
                _ = try JVMRawCode.parse(bytes, at: 2, size: size, pool: pool)
            }
        }
    }

    @Test func distinguishesAbsentAndEmptyStackMapForLargeCode() throws {
        let pool = try JVMRawConstantPool.parse(u2(2) + utf8("StackMapTable"), at: 0).pool
        let code = Array(repeating: UInt8(0x00), count: 65_536) + [0xB1]
        let absent = codePayload(code, attributes: [attribute(0xFFFF, [])])
        let empty = codePayload(code, attributes: [attribute(1, [])])
        let withoutTable = try JVMRawCode.parse(absent, at: 0, size: absent.count, pool: pool)
        let withTable = try JVMRawCode.parse(empty, at: 0, size: empty.count, pool: pool)
        #expect(withoutTable.code == code)
        #expect(withTable.code == code)
        #expect(withoutTable.stackMapTable == nil)
        #expect(withTable.stackMapTable == Data())
    }

    @Test func rejectsOutOfBoundsUnsignedLengths() throws {
        let overflowingAttribute = u2(1) + u4(.max)
        let methodBytes = method(5, attributes: [overflowingAttribute])
        #expect(LeanParser.scanJVMRawMethod(methodBytes, at: 0, codeNameIndices: [1]) == nil)
        for bytes in [
            u2(0) + u2(0) + u4(.max),
            codePayload([], attributes: []),
            codePayload([0xB1], attributes: [overflowingAttribute]),
        ] {
            #expect(throws: JVMRawCode.Invalid.self) {
                _ = try JVMRawCode.parse(bytes, at: 0, size: bytes.count, pool: JVMRawConstantPool())
            }
        }
        #expect(throws: JVMRawCode.Invalid.self) {
            _ = try JVMRawCode.parse([0], at: Int.max, size: Int.max, pool: JVMRawConstantPool())
        }
    }

    @Test func classReaderUsesCapturedCodeAndContinuesToNextMethod() throws {
        let entries: [[UInt8]] = [
            utf8("Fixture"), [7] + u2(1), utf8("java/lang/Object"), [7] + u2(3),
            utf8("run"), utf8("()V"), utf8("Code"), utf8("Opaque"), utf8("StackMapTable"),
            utf8("kotlin/jvm/internal/Intrinsics"), [7] + u2(10), utf8("reifiedOperationMarker"),
            utf8("(ILjava/lang/String;)V"), [12] + u2(12) + u2(13), [10] + u2(11) + u2(14),
            utf8("T"), [8] + u2(16), utf8("next"),
        ]
        let code: [UInt8] = [0x04, 0x12, 17, 0xB8, 0, 15, 0x01, 0xC0, 0, 4, 0x57, 0xB1]
        let payload = codePayload(code, attributes: [attribute(8, [0xFF]), attribute(9, [0, 0])])
        var bytes = u4(0xCAFEBABE) + u2(0) + u2(52) + u2(UInt16(entries.count + 1))
        bytes += entries.flatMap { $0 }
        bytes += [UInt16(0x21), 2, 4, 0, 0, 2].flatMap(u2)
        bytes += method(5, attributes: [attribute(8, [1, 2]), attribute(7, payload), attribute(8, [])])
        bytes += method(18, attributes: [])
        bytes += u2(0)

        var reader = JVMClassReader(bytes: bytes)
        let info = try reader.read()
        #expect(info.methods.map(\.name) == ["run", "next"])
        #expect(info.methods.count == 2)
        let run = try #require(info.methods.first)
        let body = try #require(run.reifiedBody)
        let analysis = try body.analyze()
        #expect(reader.offset == bytes.count)
        #expect(body.codeSize == payload.count)
        #expect(analysis.code.code == code)
        #expect(analysis.code.stackMapTable == Data([0, 0]))
        #expect(analysis.sites.first?.identifier == "T")
        #expect(info.methods.last?.reifiedBody == nil)
    }
}
