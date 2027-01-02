import Foundation
import Testing
@testable import CompilerCore
import CompilerJVMABI

struct JVMRawMethodCodeTests {
    @Test func portableIdentifierSpellingPreservesAsciiSourceAndMetadataPolicy() {
        let accepted = ["a", "Z", "_", "_9", "foo123", "when", "class", "Companion", "T0"]
        let rejected = ["", "9foo", "a$b", "foo-bar", "<init>", "a.b", "a/b",
                        "a b", "`when`", "é", "あ", "aé", "a\u{0301}", "a\n", "a\0"]
        for name in accepted {
            #expect(JVMPortableIdentifier.accepts(name), "\(name)")
        }
        for name in rejected {
            #expect(!JVMPortableIdentifier.accepts(name), "\(name.debugDescription)")
        }
    }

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

    @Test(arguments: [false, true])
    func rawCodeScannerMatchesAttributeNamesLazily(matchLast: Bool) throws {
        let payload = codePayload([0xB1], attributes: [
            attribute(2, [0, 1, 64, 5]),
            attribute(0xFFFF, [0, 3, 0xFF]),
            attribute(3, [0, 0]),
            attribute(1, []),
        ])
        let bytes: [UInt8] = [0xFF, 0xFF] + payload + [0xFF, 0xFF]
        var seen: [Int] = []
        let layout = try #require(LeanJVMRawClassfile.scanJVMRawCode(
            bytes, at: 2, size: payload.count,
            matchesStackMapName: { index in
                seen.append(index)
                return matchLast && (index == 3 || index == 2)
            }
        ))
        #expect(Array(bytes[layout.code]) == [0xB1])
        if matchLast {
            #expect(seen == [1, 3])
            let stackMap = try #require(layout.stackMap)
            #expect(Array(bytes[stackMap]) == [0, 0])
        } else {
            #expect(seen == [1, 3, 0xFFFF, 2])
            #expect(layout.stackMap == nil)
        }
    }

    @Test func invalidRawCodeRangesDoNotConsultNameMatcher() {
        let bytes = codePayload([0xB1], attributes: [attribute(1, [])])
        var seen: [Int] = []
        for (start, size) in [(Int.min, 1), (bytes.count + 1, 0), (0, -1), (0, Int.max)] {
            #expect(LeanJVMRawClassfile.scanJVMRawCode(
                bytes, at: start, size: size,
                matchesStackMapName: { index in
                    seen.append(index)
                    return true
                }
            ) == nil)
        }
        #expect(seen.isEmpty)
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

@Suite
struct JVMClassReaderCursorTests {
    @Test
    func readsBigEndianWordsFromTheCurrentPosition() throws {
        var reader = JVMClassReader(bytes: [
            0, 0x80, 0xFE, 0xDC, 0xCA, 0xFE, 0xBA, 0xBE, 0xFF, 0xFF, 0xFF, 0xFF,
        ], offset: 1)
        #expect(try reader.u1() == 0x80)
        #expect(reader.offset == 2)
        #expect(try reader.u2() == 0xFEDC)
        #expect(reader.offset == 4)
        #expect(try reader.u4() == 0xCAFEBABE)
        #expect(reader.offset == 8)
        #expect(try reader.u4() == UInt32.max)
        #expect(reader.offset == reader.bytes.count)
    }

    @Test
    func malformedClassfileUsesSharedFormatErrorAndDiagnostic() throws {
        #expect(ObjectIdentifier(JVMClassReader.Invalid.self) == ObjectIdentifier(JVMClassfileFormatError.self))
        var reader = JVMClassReader(bytes: [0, 1, 2, 3])
        do {
            _ = try reader.read()
            Issue.record("Malformed classfile was accepted")
        } catch {
            let isSharedFormatError = error is JVMClassfileFormatError
            #expect(isSharedFormatError)
            #expect(String(describing: error) == "Invalid()")
        }
        #expect(throws: JVMClassfileFormatError.self) { try JVMDescriptorCache().parse("(") }
    }

    @Test
    func commitsOnlyAvailableBytesAtEOF() throws {
        var reader = JVMClassReader(bytes: [0, 0xCA, 0xFE, 0xBA], offset: 1)
        #expect(throws: JVMClassfileFormatError.self) { try reader.u4() }
        #expect(reader.offset == 4)
    }

    @Test(arguments: [Int.min, Int.max])
    func rejectedSkipKeepsTheOriginalPosition(_ distance: Int) throws {
        var reader = JVMClassReader(bytes: [0, 0x12, 0x34], offset: 1)
        #expect(throws: JVMClassfileFormatError.self) { try reader.skip(distance) }
        #expect(reader.offset == 1)
        #expect(try reader.u2() == 0x1234)
    }

    @Test
    func allowsExactAndZeroLengthSkips() throws {
        var reader = JVMClassReader(bytes: [0x12, 0x34, 0xFF])
        try reader.skip(0)
        #expect(reader.offset == 0)
        #expect(try reader.u1() == 0x12)
        try reader.skip(2)
        #expect(reader.offset == 3)
        try reader.skip(0)
        #expect(reader.offset == 3)
        #expect(throws: JVMClassfileFormatError.self) { try reader.skip(1) }
        #expect(reader.offset == 3)
    }

    @Test
    func preservesThePositionPastEmptyInput() throws {
        var reader = JVMClassReader(bytes: [], offset: 1)
        #expect(throws: JVMClassfileFormatError.self) { try reader.u4() }
        #expect(reader.offset == 1)
    }

    @Test
    func readsConstantPoolFieldsMethodsAndAttributes() throws {
        func utf8(_ text: String) -> [UInt8] {
            [1, 0, UInt8(text.utf8.count)] + Array(text.utf8)
        }

        var bytes: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 12]
        bytes += utf8("example/Cursor")
        bytes += [7, 0, 1]
        bytes += utf8("java/lang/Object")
        bytes += [7, 0, 3]
        bytes += utf8("number")
        bytes += utf8("I")
        bytes += [3, 0x12, 0x34, 0x56, 0x78]
        bytes += utf8("ConstantValue")
        bytes += utf8("method")
        bytes += utf8("()V")
        bytes += utf8("Opaque")
        let header: [UInt8] = [0x04, 0x21, 0, 2, 0, 4, 0, 0]
        let fields: [UInt8] = [0, 1, 0, 0x19, 0, 5, 0, 6, 0, 1, 0, 8, 0, 0, 0, 2, 0, 7]
        let methods: [UInt8] = [0, 1, 0x04, 0x01, 0, 9, 0, 10, 0, 1, 0, 11, 0, 0, 0, 1, 0xEF]
        let attributes: [UInt8] = [0, 1, 0, 11, 0, 0, 0, 2, 0xAB, 0xCD]
        bytes += header + fields + methods + attributes

        var reader = JVMClassReader(bytes: bytes)
        let result = try reader.read()
        #expect(result.name == "example/Cursor")
        #expect(result.superclass == "java/lang/Object")
        let field = try #require(result.fields.first)
        #expect(field.name == "number")
        guard case let .int(value)? = field.constantValue else {
            Issue.record("Expected an integer ConstantValue")
            return
        }
        #expect(value == 0x12345678)
        let method = try #require(result.methods.first)
        #expect(method.name == "method")
        #expect(method.descriptor == "()V")
        #expect(reader.offset == bytes.count)

        var truncated = JVMClassReader(bytes: Array(bytes.dropLast()))
        #expect(throws: JVMClassfileFormatError.self) { try truncated.read() }
        #expect(truncated.offset == bytes.count - 2)
    }
}

@Suite
struct JVMClassReaderNestingTests {
    @Test
    func limitsNestedAnnotationValuesAtTheSameDepthAsArrays() throws {
        func annotations(depth: Int) -> JVMClassReader {
            let nested: [UInt8] = [0, 1, 0, 1, 0, 2, 64]
            var bytes: [UInt8] = [0, 1]
            bytes.append(contentsOf: repeatElement(nested, count: depth).joined())
            bytes.append(contentsOf: [0, 1, 0, 0])
            return JVMClassReader(bytes: bytes, strings: [1: "Lexample/Nested;", 2: "value"])
        }
        var limited = annotations(depth: 63)
        #expect(try limited.readAnnotations().count == 1)
        var excessive = annotations(depth: 64)
        #expect(throws: JVMClassfileFormatError.self) { try excessive.readAnnotations() }
    }

    @Test
    func limitsNestedReferencesInClassSignatures() throws {
        func signature(depth: Int) -> String {
            String(repeating: "Ljava/util/List<", count: depth)
                + "Ljava/lang/String;"
                + String(repeating: ">;", count: depth)
        }
        #expect(try LeanJVMRawClassfile.classSignature(signature(depth: 63)).supertypes.count == 1)
        #expect(throws: JVMClassfileFormatError.self) {
            try LeanJVMRawClassfile.classSignature(signature(depth: 64))
        }
    }
}

@Suite struct JVMConstantPoolScanLeanTests {
    private static let entries: [[UInt8]] = [
        [1, 0, 0],
        [1, 0, 3, 0x61, 0xC0, 0x80],
        [3, 1, 2, 3, 4],
        [4, 1, 2, 3, 4],
        [5, 1, 2, 3, 4, 5, 6, 7, 8],
        [6, 1, 2, 3, 4, 5, 6, 7, 8],
        [7, 1, 2],
        [8, 1, 2],
        [9, 1, 2, 3, 4],
        [10, 1, 2, 3, 4],
        [11, 1, 2, 3, 4],
        [12, 1, 2, 3, 4],
        [15, 1, 2, 3],
        [16, 1, 2],
        [17, 1, 2, 3, 4],
        [18, 1, 2, 3, 4],
        [19, 1, 2],
        [20, 1, 2],
    ]

    @Test func allTagsAndWideSlotsMatchFixture() throws {
        let entries = Self.entries
        let slots: [[UInt8]] = [[]]
            + Array(entries.prefix(5)) + [[]]
            + [entries[5], []] + Array(entries.dropFirst(6))
        try check(slots: slots)
    }

    @Test func emptyPoolAndLargestUTF8PayloadMatchFixtures() throws {
        try check(slots: [[]])
        let utf8 = [UInt8(1), 0xFF, 0xFF] + Array(repeating: UInt8(0x61), count: 65_535)
        try check(slots: [[], utf8])
    }

    @Test func maximumSlotCountIncludesLastWideContinuation() throws {
        let emptyUTF8: [UInt8] = [1, 0, 0]
        let wide: [UInt8] = [6, 1, 2, 3, 4, 5, 6, 7, 8]
        let slots: [[UInt8]] = [[]] + Array(repeating: emptyUTF8, count: 65_532) + [wide, []]
        try check(slots: slots)
    }

    private func check(slots: [[UInt8]]) throws {
        let count = UInt16(slots.count)
        let prefix: [UInt8] = [0xFE, 0xFD, 0xFC]
        let header = [UInt8(count >> 8), UInt8(truncatingIfNeeded: count)]
        let bytes = prefix + header + slots.flatMap { $0 }
        let parsed = try JVMRawConstantPool.parse(bytes + [0xFF], at: prefix.count)
        #expect(parsed.end == bytes.count)
        #expect(parsed.pool.entries == slots.map { Data($0) })
    }


    @Test
    func resolvesDirectAndIndirectReferencesWithTwoByteIndices() throws {
        let modifiedUTF8: [UInt8] = [0xC0, 0x80, 0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80]
        let slots = Array(repeating: utf8("pad"), count: 255) + [
            utf8("pkg/Owner"),
            [7] + u2(256),
            utf8("method"),
            utf8("()V"),
            [12] + u2(258) + u2(259),
            [8] + u2(258),
            [9] + u2(257) + u2(260),
            [10] + u2(257) + u2(260),
            [11] + u2(257) + u2(260),
            utf8(modifiedUTF8),
            [8] + u2(265),
            utf8(""),
            utf8("名前"),
        ]
        let pool = try parse(slots)
        #expect(pool.className(257) == "pkg/Owner")
        #expect(pool.string(261) == "method")
        for index in 262...264 {
            let member = try #require(pool.memberReference(index))
            #expect(member.owner == "pkg/Owner")
            #expect(member.name == "method")
            #expect(member.descriptor == "()V")
        }
        #expect(pool.utf8(265) == String(decoding: modifiedUTF8, as: UTF8.self))
        #expect(pool.string(266) == pool.utf8(265))
        #expect(pool.utf8(267) == "")
        #expect(pool.utf8(268) == "名前")
    }

    @Test(arguments: [0, 1, 2, 3, 4, 5, 12, 65_535])
    func rejectsInvalidReferencesInEachLink(target: Int) throws {
        let slots = [
            [5, 0, 0, 0, 0, 0, 0, 0, 1],
            [],
            [6, 0, 0, 0, 0, 0, 0, 0, 0],
            [],
            [3, 0, 0, 0, 42],
            [7] + u2(7),
            utf8("pkg/Owner"),
            utf8("field"),
            utf8("I"),
            [12] + u2(8) + u2(9),
            [9] + u2(6) + u2(10),
            [8] + u2(8),
        ]
        let pool = try parse(slots)
        #expect(pool.entries[2].isEmpty)
        #expect(pool.entries[4].isEmpty)
        #expect(pool.integer(5) == 42)

        for (index, offset) in [(6, 1), (11, 1), (11, 3), (10, 1), (10, 3), (12, 1)] {
            var broken = slots
            broken[index - 1].replaceSubrange(offset...offset + 1, with: u2(target))
            let malformed = try parse(broken)
            if index != 12 {
                #expect(malformed.memberReference(11) == nil)
            }
            if index == 6 { #expect(malformed.className(6) == nil) }
            if index == 12 { #expect(malformed.string(12) == nil) }
        }
    }

    @Test
    func emptyPoolAndWideEntries() throws {
        for empty in [JVMRawConstantPool(), try parse([])] {
            #expect(empty.utf8(1) == nil)
            #expect(empty.className(1) == nil)
            #expect(empty.string(1) == nil)
            #expect(empty.memberReference(1) == nil)
        }
        let slots = [
            [5, 0, 0, 0, 0, 0, 0, 0, 1],
            [],
            [6, 0, 0, 0, 0, 0, 0, 0, 0],
            [],
            utf8("after wide entries"),
            [7] + u2(5),
            [8] + u2(2),
            [8] + u2(4),
        ]
        let pool = try parse(slots)
        #expect(pool.className(6) == "after wide entries")
        #expect(pool.string(7) == nil)
        #expect(pool.string(8) == nil)
    }

    private func u2(_ value: Int) -> [UInt8] {
        [UInt8(value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    private func utf8(_ string: String) -> [UInt8] {
        utf8(Array(string.utf8))
    }

    private func utf8(_ bytes: [UInt8]) -> [UInt8] {
        [1] + u2(bytes.count) + bytes
    }

    private func parse(_ slots: [[UInt8]]) throws -> JVMRawConstantPool {
        let bytes = [0xCA, 0xFE, 0xBA, 0xBE] + u2(slots.count + 1) + slots.flatMap { $0 }
        let (pool, end) = try JVMRawConstantPool.parse(bytes + [0xFE], at: 4)
        #expect(end == bytes.count)
        #expect(pool.entries == [Data()] + slots.map { Data($0) })
        return pool
    }
}

@Suite struct JVMSharedMetadataCarrierTests {
    @Test
    func regexExtensionPhysicalMemberShapeLivesInIndependentABI() {
        let sequence = JVMValueType.reference("java/lang/CharSequence", nullable: false)
        let regex = JVMValueType.reference("kotlin/text/Regex", nullable: false)
        let transform = JVMValueType.reference("kotlin/jvm/functions/Function1", nullable: false)
        let list = JVMValueType.reference("java/util/List", nullable: false)
        let series = JVMValueType.reference("kotlin/sequences/Sequence", nullable: false)
        let rows: [(String, String, [JVMValueType], JVMValueType, String)] = [
            ("contains", "containsMatchIn", [], .boolean, "(Ljava/lang/CharSequence;)Z"),
            ("matches", "matches", [], .boolean, "(Ljava/lang/CharSequence;)Z"),
            ("replace", "replace", [.string], .string, "(Ljava/lang/CharSequence;Ljava/lang/String;)Ljava/lang/String;"),
            ("replace", "replace", [transform], .string, "(Ljava/lang/CharSequence;Lkotlin/jvm/functions/Function1;)Ljava/lang/String;"),
            ("replaceFirst", "replaceFirst", [.string], .string, "(Ljava/lang/CharSequence;Ljava/lang/String;)Ljava/lang/String;"),
            ("split", "split", [.int], list, "(Ljava/lang/CharSequence;I)Ljava/util/List;"),
            ("splitToSequence", "splitToSequence", [.int], series, "(Ljava/lang/CharSequence;I)Lkotlin/sequences/Sequence;"),
        ]
        for receiver: JVMValueType in [.string, sequence] {
            for (name, expectedName, tail, result, descriptor) in rows {
                let parameters = [receiver, regex] + tail
                let facade = CompilerJVMABI.JVMForeignMethod(owner: "kotlin/text/StringsKt", name: name,
                    descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor,
                    parameters: parameters, result: result, isStatic: true, isInterface: false, isAbstract: false)
                let member = facade.regexExtensionMember
                #expect(member.owner == "kotlin/text/Regex")
                #expect(member.name == expectedName)
                #expect(member.descriptor == descriptor)
                #expect(member.parameters == [sequence] + tail)
                #expect(member.result == result)
                #expect(!member.isStatic && !member.isInterface && !member.isAbstract)
            }
        }
    }

    @Test
    func rawClassfileInventoryUsesIndependentPackageCarriers() throws {
        #expect(ObjectIdentifier(CompilerCore.JVMClassInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMClassInfo.self))
        #expect(ObjectIdentifier(CompilerCore.JVMInnerClassInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMInnerClassInfo.self))
        #expect(ObjectIdentifier(CompilerCore.JVMForeignField.self) == ObjectIdentifier(CompilerJVMABI.JVMForeignField.self))
        #expect(ObjectIdentifier(CompilerCore.JVMFieldConstant.self) == ObjectIdentifier(CompilerJVMABI.JVMFieldConstant.self))
        let field: CompilerCore.JVMForeignField = CompilerJVMABI.JVMForeignField(
            name: "count", descriptor: "I", access: 0x0019, constantValue: .int(7))
        let nested: CompilerCore.JVMInnerClassInfo = CompilerJVMABI.JVMInnerClassInfo(
            name: "fixture/Owner$Nested", outerName: "fixture/Owner", innerName: "Nested", access: 0x0009)
        var info: CompilerCore.JVMClassInfo = CompilerJVMABI.JVMClassInfo(
            name: "fixture/Owner", flags: 0x2201, superclass: "java/lang/Object",
            interfaces: ["fixture/Contract"], methods: [], fields: [field],
            innerClasses: [nested], hasInnerClassesAttribute: true,
            annotations: [CompilerJVMABI.JVMAnnotation(
                descriptor: "Ljava/lang/annotation/Repeatable;", values: [("value", .classType("Lfixture/Container;"))])])
        #expect(info.isInterface && info.isAnnotation && info.hasInnerClassesAttribute)
        #expect(info.repeatableAnnotationContainer == "fixture/Container")
        #expect(info.innerClasses.first?.outerName == "fixture/Owner")
        #expect(info.fields.first?.isStatic == true && info.fields.first?.isPublic == true)
        #expect(info.fields.first?.isFinal == true && !info.isRuntimeStaticField(field))
        guard case .int(7)? = info.fields.first?.constantValue else {
            Issue.record("Expected unchanged raw field constant")
            return
        }
        #expect(info.defaultArgumentMethods.isEmpty && info.kotlinMemberProperties.isEmpty)
        #expect(info.isKotlinFileFacade == nil && info.genericSignature == nil)
        #expect(!info.hasKotlinMetadata && !info.hasEnclosingMethod)
        info.fields[0].constantValue = nil
        #expect(info.isRuntimeStaticField(info.fields[0]))
        let instance = CompilerJVMABI.JVMForeignField(name: "instance", descriptor: "I", access: 1)
        #expect(info.isRuntimeInstanceField(instance))
        info.kotlinHiddenProperties.insert(instance.name)
        #expect(!info.isRuntimeInstanceField(instance))
    }

    @Test
    func legacyDefaultImplsMatchUsesIndependentClassfileAuthority() {
        let owner = "fixture/Legacy"
        let helper = owner + "$DefaultImpls"
        let receiver = JVMValueType.reference(owner, nullable: false)
        let rows: [(String, [JVMValueType], JVMValueType, String)] = [
            ("greet", [.string], .string, "(Lfixture/Legacy;Ljava/lang/String;)Ljava/lang/String;"),
            ("greet", [.int], .string, "(Lfixture/Legacy;I)Ljava/lang/String;"),
            ("getLabel", [], .string, "(Lfixture/Legacy;)Ljava/lang/String;"),
        ]
        func method(_ owner: String, _ name: String, _ parameters: [JVMValueType], _ result: JVMValueType,
                    _ descriptor: String, staticMember: Bool, abstract: Bool = false) -> JVMForeignMethod {
            JVMForeignMethod(owner: owner, name: name, descriptor: descriptor, parameters: parameters, result: result,
                isStatic: staticMember, isInterface: !staticMember, isAbstract: abstract)
        }
        for (name, tail, result, descriptor) in rows {
            let logical = method(owner, name, tail, result,
                "(" + tail.map(\.descriptor).joined() + ")" + result.descriptor, staticMember: false, abstract: true)
            let physical = method(helper, name, [receiver] + tail, result, descriptor, staticMember: true)
            let wrongOwner = method("fixture/Other", name, [receiver] + tail, result, descriptor, staticMember: true)
            let wrongName = method(helper, name + "Other", [receiver] + tail, result, descriptor, staticMember: true)
            let wrongDescriptor = method(helper, name, tail, result, logical.descriptor, staticMember: true)
            let nonstatic = method(helper, name, [receiver] + tail, result, descriptor, staticMember: false)
            let abstract = method(helper, name, [receiver] + tail, result, descriptor, staticMember: true, abstract: true)
            func inventory(_ methods: [JVMForeignMethod]) -> CompilerJVMABI.JVMClassInfo {
                CompilerJVMABI.JVMClassInfo(name: helper, flags: 0x0031, interfaces: [], methods: methods)
            }
            let noise = [wrongOwner, wrongName, wrongDescriptor, nonstatic, abstract]
            for methods in [[], noise, [physical, physical]] {
                #expect(inventory(methods).legacyInterfaceDefault(for: logical, owner: owner) == nil)
            }
            for methods in [[physical], noise + [physical], [physical] + noise] {
                let selected = inventory(methods).legacyInterfaceDefault(for: logical, owner: owner)
                #expect(selected?.owner == helper && selected?.name == name)
                #expect(selected?.descriptor == descriptor)
                #expect(selected?.parameters == [receiver] + tail && selected?.result == result)
                #expect(selected?.isStatic == true && selected?.isAbstract == false)
            }
            #expect(inventory([physical]).legacyInterfaceDefault(for: logical, owner: owner + "Other") == nil)
        }
    }

    @Test
    func portableRangeGetterResultsLiveInTheIndependentABI() {
        let owners = [
            ("kotlin/ranges/IntRange", "java/lang/Integer"),
            ("kotlin/ranges/LongRange", "java/lang/Long"),
            ("kotlin/ranges/CharRange", "java/lang/Character"),
        ]
        let getters = ["start", "endInclusive", "endExclusive"]
        for (owner, wrapper) in owners {
            for property in getters {
                let result = CompilerJVMABI.JVMRangeGetterABI.portableResult(owner: owner, property: property)
                #expect(result == .reference(wrapper, nullable: false))
                #expect(result?.descriptor == "L" + wrapper + ";")
                #expect(result?.isNullable == false)
                #expect(result?.isPlatform == false)
            }
            for name in ["first", "last", "step", "getStart", "", "Start"] {
                #expect(CompilerJVMABI.JVMRangeGetterABI.portableResult(owner: owner, property: name) == nil)
            }
        }
        for owner in ["fixture/IntRange", "kotlin/ranges/IntProgression",
                      "kotlin/ranges/UIntRange", "kotlin/ranges/DoubleRange",
                      "kotlin/ranges/ClosedRange", "kotlin/ranges/OpenEndRange", ""] {
            for name in getters {
                #expect(CompilerJVMABI.JVMRangeGetterABI.portableResult(owner: owner, property: name) == nil)
            }
        }
    }

    @Test
    func hiddenDeprecationMetadataLivesInIndependentABI() {
        let deprecated = "Lkotlin/Deprecated;"
        let level = "Lkotlin/DeprecationLevel;"
        func annotation(_ descriptor: String, _ value: String, visible: Bool = true) -> JVMAnnotation {
            JVMAnnotation(descriptor: descriptor, values: [("level", .enumEntry(level, value))], visible: visible)
        }
        let rows: [(JVMAnnotation, Bool, Bool)] = [
            (annotation(deprecated, "HIDDEN"), true, true),
            (annotation(deprecated, "HIDDEN", visible: false), true, true),
            (annotation(deprecated, "WARNING"), false, false),
            (annotation(deprecated, "ERROR"), false, false),
            (annotation("Lfixture/Deprecated;", "HIDDEN"), true, false),
            (JVMAnnotation(descriptor: deprecated), false, false),
            (JVMAnnotation(descriptor: deprecated, values: [("level", .enumEntry("Lfixture/DeprecationLevel;", "HIDDEN"))]), false, false),
            (JVMAnnotation(descriptor: deprecated, values: [("other", .enumEntry(level, "HIDDEN"))]), false, false),
            (JVMAnnotation(descriptor: deprecated, values: [("level", .constant(.string("HIDDEN")))]), false, false),
            (annotation(deprecated, "hidden"), false, false),
        ]
        for (annotation, expectedLevel, expectedMethod) in rows {
            #expect(annotation.hasHiddenDeprecationLevel == expectedLevel)
            let method = CompilerJVMABI.JVMForeignMethod(owner: "fixture/Owner", name: "member",
                descriptor: "()V", parameters: [], result: .unit, isStatic: false,
                isInterface: false, isAbstract: false, annotations: [annotation])
            #expect(method.isHiddenByDeprecation == expectedMethod)
        }
        let plain = CompilerJVMABI.JVMForeignMethod(owner: "fixture/Owner", name: "plain",
            descriptor: "()V", parameters: [], result: .unit, isStatic: false,
            isInterface: false, isAbstract: false)
        #expect(!plain.isHiddenByDeprecation)
        var multiple = plain
        multiple.annotations = [annotation(deprecated, "WARNING"), annotation(deprecated, "HIDDEN")]
        #expect(multiple.isHiddenByDeprecation)
    }

    @Test
    func coreMetadataAliasesRetainTheIndependentABITypeIdentity() throws {
        #expect(ObjectIdentifier(CompilerCore.JVMConstant.self) == ObjectIdentifier(CompilerJVMABI.JVMConstant.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinType.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinType.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinTypeArgument.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinTypeArgument.self))
        #expect(ObjectIdentifier(CompilerCore.JVMTypeParameter.self) == ObjectIdentifier(CompilerJVMABI.JVMTypeParameter.self))
        #expect(ObjectIdentifier(CompilerCore.JVMAnnotation.self) == ObjectIdentifier(CompilerJVMABI.JVMAnnotation.self))
        #expect(ObjectIdentifier(CompilerCore.JVMAnnotationValue.self) == ObjectIdentifier(CompilerJVMABI.JVMAnnotationValue.self))

        let annotation: CompilerCore.JVMAnnotation = CompilerJVMABI.JVMAnnotation(
            descriptor: "Lfixture/Marker;", values: [("value", .array([.constant(.int(7)), .classType("Ljava/lang/String;")]))]
        )
        let parameter: CompilerCore.JVMTypeParameter = CompilerJVMABI.JVMTypeParameter(
            id: 1, name: "T", variance: 2,
            bounds: [.named("fixture/Base", [CompilerJVMABI.JVMKotlinTypeArgument(
                type: .parameter(1, nullable: false, definitelyNotNull: true), variance: 2
            )], nullable: false)], signature: "Lfixture/Base<TT;>;", annotations: [annotation], isReified: true
        )
        #expect(parameter.id == 1)
        #expect(parameter.name == "T")
        #expect(parameter.variance == 2)
        #expect(parameter.signature == "Lfixture/Base<TT;>;")
        #expect(parameter.isReified)
        let bound = try #require(parameter.bounds.first)
        guard case let .named(name, arguments, nullable) = bound,
              case .parameter(1, false, true)? = arguments.first?.type else {
            Issue.record("Expected the unchanged recursive Kotlin bound")
            return
        }
        #expect(name == "fixture/Base")
        #expect(!nullable)
        #expect(arguments.first?.variance == 2)
        let marker = try #require(parameter.annotations.first)
        #expect(marker.descriptor == "Lfixture/Marker;")
        #expect(marker.visible)
        guard case let .array(values)? = marker.values.first?.1,
              values.count == 2, case .constant(.int(7)) = values[0],
              case .classType("Ljava/lang/String;") = values[1] else {
            Issue.record("Expected unchanged nested annotation constant/class payload")
            return
        }
    }

    @Test
    func explicitJvmNameIsPhysicalClassfileMetadataInIndependentABI() {
        let descriptor = CompilerJVMABI.JVMForeignMethod.jvmNameAnnotationDescriptor
        #expect(descriptor == "Lkotlin/jvm/JvmName;")
        func annotation(_ name: String, visible: Bool = true) -> JVMAnnotation {
            JVMAnnotation(descriptor: descriptor, values: [("name", .constant(.string(name)))], visible: visible)
        }
        let rows: [([JVMAnnotation], Bool)] = [
            ([], false),
            ([annotation("readValue")], true),
            ([annotation("readValue", visible: false)], true),
            ([annotation("sourceValue")], false),
            ([annotation("ReadValue")], false),
            ([JVMAnnotation(descriptor: "Lfixture/JvmName;", values: [("name", .constant(.string("readValue")))])], false),
            ([JVMAnnotation(descriptor: descriptor)], false),
            ([JVMAnnotation(descriptor: descriptor, values: [("value", .constant(.string("readValue")))])], false),
            ([JVMAnnotation(descriptor: descriptor, values: [("name", .constant(.int(42)))])], false),
            ([annotation("sourceValue"), annotation("readValue")], true),
            ([JVMAnnotation(descriptor: descriptor, values: [("other", .constant(.string("ignored"))), ("name", .constant(.string("readValue")))])], true),
            ([annotation("")], false),
        ]
        for (annotations, expected) in rows {
            let method = CompilerJVMABI.JVMForeignMethod(owner: "fixture/Owner", name: "readValue",
                descriptor: "()Ljava/lang/String;", parameters: [], result: .string,
                isStatic: false, isInterface: false, isAbstract: false, annotations: annotations)
            #expect(method.hasExplicitJvmNameAnnotation == expected)
        }
    }

    @Test
    func decodedKotlinClassMetadataUsesIndependentPackageRecords() {
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinClassMetadata.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinClassMetadata.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinFunctionInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinFunctionInfo.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinParameterInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinParameterInfo.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinPropertyInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinPropertyInfo.self))
        #expect(ObjectIdentifier(CompilerCore.JVMKotlinTypeAliasInfo.self) == ObjectIdentifier(CompilerJVMABI.JVMKotlinTypeAliasInfo.self))
        let unit: CompilerCore.JVMKotlinType = .named("kotlin/Unit", [], nullable: false)
        let parameter: CompilerCore.JVMKotlinParameterInfo = CompilerJVMABI.JVMKotlinParameterInfo(
            name: "value", type: unit, varargType: nil, hasDefault: true)
        func function(_ name: String, physical: String, flags: Int) -> CompilerJVMABI.JVMKotlinFunctionInfo {
            CompilerJVMABI.JVMKotlinFunctionInfo(name: name, jvmName: physical, descriptor: "(I)V", flags: flags,
                typeParameters: [], receiver: nil, parameters: [parameter], result: unit)
        }
        let first = function("first", physical: "physical", flags: 6 | 256)
        let other = function("other", physical: "other", flags: 4 | 32)
        let last = function("last", physical: "physical", flags: 6 | 512 | 8192)
        let property: CompilerCore.JVMKotlinPropertyInfo = CompilerJVMABI.JVMKotlinPropertyInfo(
            flags: 32, getter: "getValue", setter: nil)
        let alias: CompilerCore.JVMKotlinTypeAliasInfo = CompilerJVMABI.JVMKotlinTypeAliasInfo(
            name: "Alias", typeParameters: [], underlyingType: unit, expandedType: nil,
            isPublic: true, isProtected: false)
        let metadata: CompilerCore.JVMKotlinClassMetadata = CompilerJVMABI.JVMKotlinClassMetadata(
            classFlags: 6 << 6, companion: "Companion", typeParameters: [],
            functions: [first, other, last], properties: [property], typeAliases: [alias], isPackage: false)
        #expect(metadata.isCompanion && !metadata.isPackage)
        #expect(metadata.functions.map(\.name) == ["first", "other", "last"])
        #expect(metadata.functionIndicesByJVMName == ["physical": [0, 2], "other": [1]])
        #expect(first.isPublic && first.isOperator)
        #expect(other.isProtected && other.isAbstract)
        #expect(last.isPublic && last.isInfix && last.isSuspend)
        #expect(metadata.functions.first?.parameters.first?.hasDefault == true)
        #expect(metadata.properties.first?.isAbstract == true && metadata.properties.first?.setter == nil)
        #expect(metadata.typeAliases.first?.isPublic == true && metadata.typeAliases.first?.expandedType == nil)
    }
}
