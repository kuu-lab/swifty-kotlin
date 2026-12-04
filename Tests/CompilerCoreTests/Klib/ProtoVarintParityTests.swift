@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ProtoVarintParityTests {
    @Test
    func matchesLegacyAcrossEveryTerminalByteAndWidth() throws {
        for width in 0...9 {
            let continued = Array(repeating: UInt8(0xFF), count: width)
            try check(([0, 0] + continued)[...], skipping: 2)
            for byte in UInt8.min...UInt8.max {
                try check(([0, 0] + continued + [byte, 0x2A])[...], skipping: 2)
            }
        }
        for byte in UInt8(0)...1 {
            try check((Array(repeating: 0x80, count: 9) + [byte])[...], skipping: 0)
        }
    }

    @Test
    func matchesLegacyOnKotlinNativeKlibPayloads() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/basics.klib")
        let container = try KlibContainer(path: fixture.path)
        let paths = container.entryPaths().filter { $0.hasSuffix(".knm") }
        try #require(!paths.isEmpty)
        for path in paths {
            try compareAtEveryOffset(container.read(path))
        }
    }

    @Test
    func matchesLegacyOnKotlinJvmMetadataPayload() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerBackendTests/Fixtures/ImportedComposeMultiDefaultMasks/PanelKt.class")
        var reader = JVMClassReader(bytes: Array(try Data(contentsOf: fixture)))
        let file = try reader.read()
        let annotation = try #require(file.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
        let value = try #require(annotation.values.first { $0.0 == "d1" }?.1)
        guard case .array(let chunks) = value else {
            Issue.record("missing JVM metadata data1 array")
            return
        }
        let units = chunks.flatMap { chunk -> [UInt16] in
            guard case .constant(.string(let text)) = chunk else {
                Issue.record("non-string JVM metadata data1 entry")
                return []
            }
            return Array(text.utf16)
        }
        try #require(units.first == 0)
        let bytes = try units.dropFirst().map { unit in try #require(UInt8(exactly: unit)) }
        try compareAtEveryOffset(bytes)
        let decoded = try JVMKotlinClassMetadata.read(annotation)
        let metadata = try #require(decoded)
        #expect(metadata.functions.first { $0.name == "renderTopLevel" }?.parameters.count == 32)
        let method = try #require(file.methods.first { $0.name == "renderTopLevel" })
        #expect(method.kotlinFunction?.parameters.count == 32)
    }

    private func compareAtEveryOffset(_ bytes: [UInt8]) throws {
        try #require(!bytes.isEmpty)
        for start in bytes.startIndex...bytes.endIndex {
            try check(bytes[start...], skipping: 0)
        }
    }

    private func check(_ bytes: ArraySlice<UInt8>, skipping count: Int) throws {
        var cursor = ProtoCursor(bytes)
        _ = try cursor.readBytes(count)
        var legacyPosition = cursor.position
        let expected = legacyReadVarint(bytes, at: &legacyPosition)
        let actual: Result<UInt64, KlibFormatError>
        do {
            actual = .success(try cursor.readVarint())
        } catch let error as KlibFormatError {
            actual = .failure(error)
        }
        #expect(actual == expected)
        #expect(cursor.position == legacyPosition)

        var lengthCursor = ProtoCursor(bytes)
        _ = try lengthCursor.readBytes(count)
        let start = lengthCursor.position
        let expectedPayload = expected.flatMap { value -> Result<ArraySlice<UInt8>, KlibFormatError> in
            guard let length = Int(exactly: value) else {
                return .failure(.corruptProto("length-delimited field is too large"))
            }
            guard length <= bytes.endIndex - legacyPosition else {
                return .failure(.corruptProto("truncated length-delimited field"))
            }
            return .success(bytes[legacyPosition ..< legacyPosition + length])
        }
        let actualPayload: Result<ArraySlice<UInt8>, KlibFormatError>
        do {
            actualPayload = .success(try lengthCursor.readLengthDelimited())
        } catch let error as KlibFormatError {
            actualPayload = .failure(error)
        }
        #expect(actualPayload == expectedPayload)
        switch expectedPayload {
        case .success(let payload):
            #expect(lengthCursor.position == payload.endIndex)
        case .failure:
            #expect(lengthCursor.position == start)
        }
    }

    private func legacyReadVarint(_ bytes: ArraySlice<UInt8>, at position: inout Int) -> Result<UInt64, KlibFormatError> {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while position < bytes.endIndex {
            let byte = bytes[position]
            position += 1
            guard shift < 63 || byte & 0xFE == 0 else {
                return .failure(.corruptProto("varint exceeds 64 bits"))
            }
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return .success(result) }
            shift += 7
            guard shift < 64 else {
                return .failure(.corruptProto("varint exceeds 64 bits"))
            }
        }
        return .failure(.corruptProto("truncated varint"))
    }
    @Test("Generated scan resolves directly through the typed dispatch")
    func directGeneratedScan() {
        // 0x96 0x01 = 150 in two bytes
        let result = LeanParser.runScan(ProtoVarintInput(bytes: [0x96, 0x01]))
        #expect(result != nil)
        #expect(result?.outcome == 0)
        #expect(result?.value == 150)
        #expect(result?.consumed == 2)
        // truncated continuation byte
        let truncated = LeanParser.runScan(ProtoVarintInput(bytes: [0x96]))
        #expect(truncated?.outcome == 1)
    }

}
