#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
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
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: size) != nil)
                try payload.cacheDecodedPayload(limit: size)
                let types = try payload.readOnlyCollectionSupertypes(byteLimit: size)
                #expect(info.kotlinReadOnlyCollectionSupertypes == types)
                #expect(types["java/util/List"] == "kotlin.collections.List<kotlin.String?>")
                #expect(try LeanParser.decodeKotlinMetadata(chunks, limit: size - 1) == nil)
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
}
#endif
