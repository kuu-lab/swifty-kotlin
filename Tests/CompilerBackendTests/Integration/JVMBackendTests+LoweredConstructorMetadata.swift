#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func jvmLoweredConstructorDescriptorFallback(legacy: Bool) throws {
        let fields = parameter(name: 0, type: 2) + parameter(name: 1, type: 3, flags: 2)
        let constructors = [
            fields + signature(descriptorIndex: 4),
            fields + signature(descriptorIndex: 99),
            fields,
            field(1, 4) + parameter(name: 0, type: 2) + parameter(name: 1, type: 3)
                + signature(descriptorIndex: 5),
            fields + signature(descriptorIndex: 6),
            fields + signature(descriptorIndex: 7),
            fields + signature(descriptorIndex: 8),
            parameter(name: 0, type: 99, flags: 2),
            field(1, 8) + fields + signature(descriptorIndex: 4),
        ]
        let strings = [
            "id", "label", "kotlin/Int", "kotlin/String", "(JLjava/lang/String;)V",
            "(ILjava/lang/String;Lkotlin/jvm/internal/DefaultConstructorMarker;)V",
            "(I)V", "(ILjava/lang/String;)I", "(ILjava/lang/String)V",
        ]
        let stringTable = message(1, field(1, UInt64(strings.count)))
        let bytes = varint(UInt64(stringTable.count)) + stringTable
            + constructors.flatMap { message(8, $0) }
        let units = legacy ? legacyUnits(bytes) : [0] + bytes.map(UInt16.init)
        var payload = JVMKotlinMetadataPayload()
        payload.version = legacy ? [1, 9, 0] : [2, 4, 0]
        payload.data1 = [String(decoding: units, as: UTF16.self)]
        payload.data2 = strings

        let result = try payload.constructorsWithLoweredParameters(byteLimit: units.count)
        #expect(result.map(\.descriptor) == [
            "(JLjava/lang/String;)V", "(ILjava/lang/String;)V", "(ILjava/lang/String;)V", "(ILjava/lang/String;)V",
        ])
        #expect(result.map(\.visibility) == ["", "", "", "protected "])
        #expect(result.map { $0.parameters.map(\.name) } == Array(repeating: ["id", "label"], count: 4))
        #expect(result.map { $0.parameters.map(\.sourceType) } == Array(repeating: ["kotlin.Int", "kotlin.String"], count: 4))
        #expect(result.map { $0.parameters.map(\.hasDefaultValue) } == [
            [false, true], [false, true], [false, true], [false, false],
        ])
    }

    @Test(arguments: [nil, "1.9.0"] as [String?])
    func jvmLoweredConstructorMetadataImportsKotlinJAR(metadataVersion: String?) throws {
        try withWorkspace { root in
            let source = """
            package dep

            @JvmInline value class Token(val raw: Long)
            class WithMarker(val token: Token, val label: String)
            open class WithDefaults protected constructor(val id: Int, val label: String = "default")
            class Hidden internal constructor(val id: Int = 1)
            """
            try source.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let metadataFlags = metadataVersion.map { ["-Xmetadata-version=\($0)"] } ?? []
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path] + metadataFlags, root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let index = try JVMClasspathIndex.load([library.path])
            let markerConstructors = try #require(index.classes["dep/WithMarker"]).kotlinLoweredConstructors
            let defaultConstructors = try #require(index.classes["dep/WithDefaults"]).kotlinLoweredConstructors
            try #require(markerConstructors.count == 1)
            try #require(defaultConstructors.count == 1)
            let marker = markerConstructors[0]
            #expect(marker.source.descriptor == "(JLjava/lang/String;)V")
            #expect(marker.entry.descriptor == "(JLjava/lang/String;Lkotlin/jvm/internal/DefaultConstructorMarker;)V")
            #expect(marker.defaults == nil)
            #expect(marker.source.visibility.isEmpty)
            #expect(marker.source.parameters.map(\.name) == ["token", "label"])
            #expect(marker.source.parameters.map(\.sourceType) == ["dep.Token", "kotlin.String"])
            #expect(marker.source.parameters.map(\.hasDefaultValue) == [false, false])

            let defaults = defaultConstructors[0]
            #expect(defaults.source.descriptor == "(ILjava/lang/String;)V")
            #expect(defaults.entry.descriptor == defaults.source.descriptor)
            #expect(defaults.defaults?.descriptor == "(ILjava/lang/String;ILkotlin/jvm/internal/DefaultConstructorMarker;)V")
            #expect(defaults.source.visibility == "protected ")
            #expect(defaults.source.parameters.map(\.name) == ["id", "label"])
            #expect(defaults.source.parameters.map(\.hasDefaultValue) == [false, true])

            #expect(try #require(index.classes["dep/Hidden"]).kotlinLoweredConstructors.isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func directSupertypeQueriesStayIndependentOnMalformedNestedArguments(legacy: Bool) throws {
        let strings = ["kotlin/collections/List", "kotlin/String", "fixture/Parent", "kotlin/Comparable"]
        let stringTable = message(1, field(1, UInt64(strings.count)))
        let string = field(6, 1)
        let nullableString = string + field(3, 1)
        func generic(_ name: UInt64, _ type: [UInt8]) -> [UInt8] {
            field(6, name) + message(2, message(2, type))
        }
        func payload(malformed: Bool) -> (JVMKotlinMetadataPayload, Int) {
            // Inline List<String>, then indexed List<String?> (last match
            // wins); Comparable retains its first-match rule.
            var declaration = message(6, generic(0, string))
            declaration += message(6, generic(3, string))
            declaration += message(6, generic(3, nullableString))
            declaration += message(6, field(6, 2) + message(2, malformed ? [0] : message(2, string)))
            declaration += message(30, message(1, generic(0, nullableString)))
            declaration += field(2, 0)
            let bytes = varint(UInt64(stringTable.count)) + stringTable + declaration
            let units = legacy ? legacyUnits(bytes) : [0] + bytes.map(UInt16.init)
            var payload = JVMKotlinMetadataPayload()
            payload.version = legacy ? [1, 9, 0] : [2, 4, 0]
            payload.data1 = [String(decoding: units, as: UTF16.self)]
            payload.data2 = strings
            return (payload, units.count)
        }
        for malformed in [false, true] {
            var (metadata, limit) = payload(malformed: malformed)
            try metadata.cacheDecodedPayload(limit: limit)
            let direct = try #require(try metadata.directSupertypes(byteLimit: limit))
            let collections = ["java/util/List": "kotlin.collections.List<kotlin.String?>"]
            #expect(try direct.readOnlyCollectionSupertypes() == collections)
            if malformed {
                #expect(throws: (any Error).self) { try direct.parameterizedSupertypes() }
                #expect(throws: (any Error).self) { try direct.kotlinSupertypes() }
            } else {
                #expect(try direct.parameterizedSupertypes() == ["fixture/Parent": ["kotlin.String"]])
                #expect(try direct.kotlinSupertypes()["fixture/Parent"] == "fixture.Parent<kotlin.String>")
            }
            // A failed generic query must not hide an unrelated valid query.
            #expect(try direct.comparableSupertype() == "kotlin.Comparable<kotlin.String>")
            #expect(try direct.readOnlyCollectionSupertypes() == collections)
            #expect(try metadata.readOnlyCollectionSupertypes(byteLimit: limit) == collections)
        }
    }

    private func parameter(name: UInt64, type: UInt64, flags: UInt64 = 0) -> [UInt8] {
        message(2, field(1, flags) + field(2, name) + message(3, field(6, type)))
    }

    private func signature(descriptorIndex: UInt64) -> [UInt8] {
        message(100, field(2, descriptorIndex))
    }

    private func field(_ number: UInt64, _ value: UInt64) -> [UInt8] {
        varint(number << 3) + varint(value)
    }

    private func message(_ number: UInt64, _ bytes: [UInt8]) -> [UInt8] {
        varint((number << 3) | 2) + varint(UInt64(bytes.count)) + bytes
    }

    private func varint(_ value: UInt64) -> [UInt8] {
        if value < 128 { return [UInt8(value)] }
        return [UInt8(value & 127) | 128] + varint(value >> 7)
    }

    private func legacyUnits(_ bytes: [UInt8]) -> [UInt16] {
        var units: [UInt16] = [0xffff]
        var bits = 0
        var buffer: UInt16 = 0
        for byte in bytes {
            buffer |= UInt16(byte) << bits
            bits += 8
            while bits >= 7 {
                units.append((buffer + 1) & 0x7f)
                buffer >>= 7
                bits -= 7
            }
        }
        if bits > 0 {
            units.append(buffer + 1)
        }
        return units
    }
}
#endif
