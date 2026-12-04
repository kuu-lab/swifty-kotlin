@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMMetadataStringsTests {
    @Test
    func resolvesSourcesAndOperationsInMetadataOrder() throws {
        let records = [
            integer(2, 8) + bytes(6, Array("xL雪@😀;z".utf8)) + integer(3, 2)
                + bytes(4, [1, 7]) + integer(5, 64) + integer(5, 36),
            integer(1, 2) + integer(2, 1),
            integer(2, 44) + integer(3, 1),
            bytes(4, [0, 1]),
            bytes(6, []),
            integer(3, 1),
            integer(3, 99) + bytes(4, [3, 1]) + bytes(5, varint(65536) + [46]),
        ]
        let strings = [
            "ignored", "ignored", "ignored", "pkg/A$B", "😀", "ignored", "$\u{0301}", "$", "末尾",
        ]
        let nestedSeparator = "$\u{0301}".replacingOccurrences(of: "$", with: ".")
        let expected = ["雪.😀", "kotlin/Nothing", "kotlin/Nothing", "pkg/A.B", "�", "", nestedSeparator, "$", "末尾"]
        let functions = strings.indices.map { index in bytes(9, integer(2, index) + integer(7, 0)) }.flatMap { $0 }
        let classMessage = functions + bytes(30, bytes(1, integer(6, 2)))
        let decoded = try JVMKotlinClassMetadata.read(annotation(records, strings, classMessage))
        let metadata = try #require(decoded)
        #expect(metadata.functions.map(\.name) == expected)
        for function in metadata.functions {
            guard case .named(let name, _, false) = function.result else {
                Issue.record("expected an indexed result type")
                continue
            }
            #expect(name == "kotlin/Nothing")
        }
    }

    @Test
    func predefinedIndexesTerminateEvenWhenRecordPositionsMatch() throws {
        let records = [integer(2, 1), integer(2, 0), integer(2, 2)]
        let strings = ["zero", "one", "two"]
        let expected = ["kotlin/Nothing", "kotlin/Any", "kotlin/Unit"]
        for index in strings.indices {
            let decoded = try JVMKotlinClassMetadata.read(annotation(records, strings, integer(4, index)))
            let metadata = try #require(decoded)
            #expect(metadata.companion == expected[index])
        }
    }

    @Test(arguments: [[0xC0, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE9, 0x9B]] as [[UInt8]])
    func rejectsInvalidLiteralUTF8EvenWithValidPredefinedIndex(_ invalid: [UInt8]) {
        let record = bytes(6, invalid) + integer(2, 8)
        #expect(throws: JVMClassReader.Invalid.self) {
            try JVMKotlinClassMetadata.read(annotation([record], ["fallback"], integer(4, 0)))
        }
    }

    @Test
    func rejectsInvalidRangesAndNameIndexes() {
        let malformed = [
            annotation([integer(1, 0)], ["text"], integer(4, 0)),
            annotation([integer(1, 2)], ["text"], integer(4, 0)),
            annotation([[], []], ["text"], integer(4, 0)),
            annotation([], ["text"], integer(4, 1)),
        ]
        for annotation in malformed {
            #expect(throws: JVMClassReader.Invalid.self) {
                try JVMKotlinClassMetadata.read(annotation)
            }
        }
    }

    @Test
    func readsKotlincClassFixture() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/PanelKt.class")
        var reader = JVMClassReader(bytes: Array(try Data(contentsOf: fixture)))
        let info = try reader.read()
        let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        let decoded = try JVMKotlinClassMetadata.read(annotation)
        let metadata = try #require(decoded)
        let function = try #require(metadata.functions.first { $0.name == "renderTopLevel" })
        #expect(function.jvmName == "renderTopLevel")
        #expect(function.parameters.count == 32)
        #expect(function.parameters.first?.name == "p0")
    }

    private func annotation(_ records: [[UInt8]], _ strings: [String], _ message: [UInt8]) -> JVMAnnotation {
        let table = records.flatMap { bytes(1, $0) }
        let payload = [UInt8(0)] + varint(table.count) + table + message
        let d1 = String(decoding: payload.map(UInt16.init), as: UTF16.self)
        return JVMAnnotation(descriptor: "Lkotlin/Metadata;", values: [
            ("d1", .array([.constant(.string(d1))])),
            ("d2", .array(strings.map { .constant(.string($0)) })),
        ])
    }

    private func integer(_ field: Int, _ value: Int) -> [UInt8] {
        varint(field << 3) + varint(value)
    }

    private func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] {
        varint((field << 3) | 2) + varint(value.count) + value
    }

    private func varint(_ value: Int) -> [UInt8] {
        var value = value
        var result: [UInt8] = []
        while value >= 128 {
            result.append(UInt8(value & 127) | 128)
            value >>= 7
        }
        result.append(UInt8(value))
        return result
    }
}
