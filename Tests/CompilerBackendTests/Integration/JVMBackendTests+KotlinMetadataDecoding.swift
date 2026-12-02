#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kotlinMetadataDecodingMatchesSwift() throws {
        func strings(_ chunks: [[UInt16]]) -> [String] {
            chunks.map { String(decoding: $0, as: UTF16.self) }
        }

        let inputs: [[[UInt16]]] = [
            [], [[]], [[], []], [[0]], [[0xFFFF]], [[1]], [[127]], [[0, 0, 255], [], [128, 1]],
            [[0, 256]], [[0, 0xFFFF]], [[1, 128]], [[0xFFFF, 128]], [[0xFFFF, 1], [0xFFFF]],
            [[], [0, 127]], [[], [0xFFFF, 1]], [[0, 0xD83D, 0xDE00]],
        ]
        for input in inputs {
            let chunks = strings(input)
            for limit in -1...6 {
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: limit) == swiftMetadataBytes(chunks, limit: limit),
                        "Chunks \(input), limit \(limit)")
            }
        }

        var seed: UInt32 = 4870
        for length in 0...32 {
            let units = (0..<length).map { _ -> UInt16 in
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return UInt16((seed >> 24) & 127)
            }
            for marker: [UInt16] in [[], [0xFFFF]] {
                let whole = strings([marker + units])
                let expected = swiftMetadataBytes(whole, limit: length)
                for boundary in 0...length {
                    if marker.isEmpty && boundary == 0 { continue }
                    let split = strings([marker + units.prefix(boundary), [], Array(units.dropFirst(boundary))])
                    #expect(try LeanParser.decodeKotlinMetadata(split, limit: length) == expected,
                            "Length \(length), marker \(marker), split at \(boundary)")
                    #expect(try LeanParser.decodeKotlinMetadata(split, limit: length - 1)
                        == swiftMetadataBytes(split, limit: length - 1))
                }
            }
        }

        let fullChunk = String(repeating: "\u{007F}", count: 65_535)
        let legacy = ["\u{FFFF}", fullChunk, fullChunk]
        let limit = 2 * fullChunk.utf16.count
        #expect(try LeanParser.decodeKotlinMetadata(legacy, limit: limit) == swiftMetadataBytes(legacy, limit: limit))
    }

    @Test
    func kotlinMetadataEncodingsPreserveTypesAndDiagnostics() throws {
        try withWorkspace { root in
            try """
                package fixture

                abstract class NullableItems : List<String?>
                """.write(to: root.appendingPathComponent("NullableItems.kt"), atomically: true, encoding: .utf8)
            var expectedDiagnostics: [String]?
            for legacy in [false, true] {
                let dependency = root.appendingPathComponent(legacy ? "legacy" : "direct")
                let compiled = try jvmTool(
                    "kotlinc", ["-J-Dkotlin.jvm.serialization.use8to7=\(legacy)", "NullableItems.kt", "-d", dependency.path],
                    root: root
                )
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")

                let classFile = dependency.appendingPathComponent("fixture/NullableItems.class")
                var reader = JVMClassReader(bytes: Array(try Data(contentsOf: classFile)))
                let info = try reader.read()
                let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
                func strings(_ key: String) -> [String] {
                    guard case let .array(values) = annotation.values.first(where: { $0.0 == key })?.1 else { return [] }
                    return values.compactMap { value in
                        guard case let .constant(.string(string)) = value else { return nil }
                        return string
                    }
                }
                let chunks = strings("d1")
                let marker = try #require(chunks.first?.utf16.first)
                #expect((marker != 0) == legacy)
                var payload = JVMKotlinMetadataPayload()
                payload.version = [2]
                payload.data1 = chunks
                payload.data2 = strings("d2")
                let size = chunks.reduce(0) { $0 + $1.utf16.count } - (marker == 0 || marker == 0xFFFF ? 1 : 0)
                try #require(size > 0)
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: size) == swiftMetadataBytes(chunks, limit: size))
                try payload.cacheDecodedPayload(limit: size)
                let types = try payload.readOnlyCollectionSupertypes(byteLimit: size)
                #expect(info.kotlinReadOnlyCollectionSupertypes == types)
                #expect(types["java/util/List"] == "kotlin.collections.List<kotlin.String?>")
                #expect(swiftMetadataBytes(chunks, limit: size - 1) == nil)
                #expect(throws: JVMClassReader.Invalid.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size - 1)
                }
                try payload.cacheDecodedPayload(limit: size - 1)
                #expect(throws: JVMClassReader.Invalid.self) {
                    try payload.readOnlyCollectionSupertypes(byteLimit: size - 1)
                }

                func consumer(access: String) -> String {
                    """
                        import fixture.NullableItems
                        import java.util.Objects

                        fun probe(items: NullableItems) {
                            items.forEach { println(it\(access)length) }
                            println(Objects.requireNonNull("x"))
                        }
                        """
                }
                let (_, accepted, safeDiagnostics) = try m22Build(
                    root: root, sources: [("Safe.kt", consumer(access: "?."))],
                    name: "\(legacy)-safe.jar", classpath: [dependency.path]
                )
                try #require(accepted == 0, "\(safeDiagnostics.map(\.message))")
                let (_, rejected, unsafeDiagnostics) = try m22Build(
                    root: root, sources: [("Unsafe.kt", consumer(access: "."))],
                    name: "\(legacy)-unsafe.jar", classpath: [dependency.path]
                )
                #expect(rejected != 0)
                let errors = unsafeDiagnostics.filter { $0.severity == .error }.map { "\($0.code) \($0.message)" }
                #expect(errors.contains { $0.contains("nullable receiver") })
                if let expectedDiagnostics {
                    #expect(errors == expectedDiagnostics)
                } else {
                    expectedDiagnostics = errors
                }
            }
        }
    }

    private func swiftMetadataBytes(_ chunks: [String], limit: Int) -> [UInt8]? {
        let marker = chunks.first?.utf16.first
        let rawBytes = marker == 0
        let hasMarker = rawBytes || marker == 0xFFFF
        var bytes: [UInt8] = []
        var buffer: UInt16 = 0
        var bits = 0
        var unitCount = 0
        for (index, chunk) in chunks.enumerated() {
            for unit in chunk.utf16.dropFirst(index == 0 && hasMarker ? 1 : 0) {
                guard unitCount < limit else { return nil }
                unitCount += 1
                if rawBytes {
                    guard let byte = UInt8(exactly: unit) else { return nil }
                    bytes.append(byte)
                } else {
                    guard unit <= 0x7F else { return nil }
                    buffer |= ((unit + 0x7F) & 0x7F) << bits
                    bits += 7
                    if bits >= 8 {
                        bytes.append(UInt8(truncatingIfNeeded: buffer))
                        buffer >>= 8
                        bits -= 8
                    }
                }
            }
        }
        return bytes
    }
}
#endif
