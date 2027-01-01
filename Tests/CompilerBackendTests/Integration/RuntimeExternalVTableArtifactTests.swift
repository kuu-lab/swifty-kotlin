@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RuntimeExternalVTableArtifactTests {
    @Test(arguments: [0, 2])
    func actualProjectLibraryRetainsExactInheritedRuntimeSlots(level: Int) throws {
        let optimization = try #require(OptimizationLevel(rawValue: level))
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let producerSource = directory.appendingPathComponent("GeneratedInput.kt")
        try """
            import java.io.InputStream
            open class GeneratedParent : InputStream() {
                override fun read(): Int = 65
                override fun read(buffer: ByteArray, offset: Int, count: Int): Int =
                    super.read(buffer, offset, count)
                override fun available(): Int = super.available()
                override fun close() { super.close() }
            }
            class GeneratedChild : GeneratedParent() {
                override fun read(): Int = 66
            }
            """.write(to: producerSource, atomically: true, encoding: .utf8)
        let library = directory.appendingPathComponent("GeneratedInput.kklib")
        let producer = CompilerOptions(
            moduleName: "GeneratedInput", inputs: [producerSource.path], outputPath: library.path,
            emit: .library, target: .hostDefault(), optLevel: optimization,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: producer))
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let objects = try #require(manifest["objects"] as? [String])
        #expect(!objects.isEmpty)
        for object in objects { #expect(try Data(contentsOf: library.appendingPathComponent(object)).count > 0) }
        let metadataURL = library.appendingPathComponent("metadata.bin")
        let metadata = try Data(contentsOf: metadataURL)
        let records = MetadataDecoder().decode(metadata)
        let layout = try #require(records.first { $0.fqName == "GeneratedChild" })
        let token = try #require(layout.vtableSlots)
        #expect(!records.contains { $0.fqName.hasPrefix("java.io.InputStream.") })
        let marker = try #require(token.split(separator: "|").map(String.init).first {
            $0.hasPrefix("rfunc:__kk_input_stream_read_bytes:java.io.InputStream.read#1#0#") && $0.hasSuffix("@5")
        })
        #expect(token.contains("rfunc:__kk_input_stream_read_range:java.io.InputStream.read#3#0#"))
        let consumerSource = directory.appendingPathComponent("Consumer.kt")
        try """
            import java.io.InputStream
            fun full(buffer: ByteArray): Int {
                val stream: InputStream = GeneratedChild()
                return stream.read(buffer)
            }
            fun range(buffer: ByteArray): Int {
                val stream: InputStream = GeneratedChild()
                return stream.read(buffer, 0, 1)
            }
            """.write(to: consumerSource, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("consumer.ll")
        let consumer = CompilerOptions(
            moduleName: "Consumer", inputs: [consumerSource.path], outputPath: output.path,
            emit: .llvmIR, searchPaths: [library.path], target: .hostDefault(),
            optLevel: optimization, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: consumer))
        let llvm = try String(contentsOf: output, encoding: .utf8)
        #expect(llvm.contains("ptrtoint (ptr @__kk_input_stream_read_bytes"))
        #expect(llvm.range(of: #"call i64 @__kk_vtable_lookup\(i64 [^,]+, i64 5\)"#, options: .regularExpression) != nil)

        // A forged slot retains the real producer object, compact index and
        // body extent; only the authenticated declaration's numeric slot is
        // changed. Never let an arity fallback remap it to its sibling.
        var corrupted = metadata
        let span = try #require(corrupted.range(of: Data(marker.utf8)))
        corrupted[span.upperBound - 1] = UInt8(ascii: "4")
        let corruptedChild = try #require(MetadataDecoder().decode(corrupted).first { $0.fqName == "GeneratedChild" })
        #expect(corruptedChild.vtableSlots?.contains(marker) == false)
        #expect(corruptedChild.vtableSlots?.contains(String(marker.dropLast()) + "4") == true)
        let badLibrary = directory.appendingPathComponent("CorruptedInput.kklib")
        try FileManager.default.copyItem(at: library, to: badLibrary)
        try corrupted.write(to: badLibrary.appendingPathComponent("metadata.bin"))
        let invalidOptions = CompilerOptions(
            moduleName: "InvalidConsumer", inputs: [consumerSource.path],
            outputPath: directory.appendingPathComponent("invalid.ll").path,
            emit: .llvmIR, searchPaths: [badLibrary.path], target: .hostDefault(),
            optLevel: optimization, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let rejected = makeTestDriver().runForTesting(options: invalidOptions)
        #expect(rejected.exitCode != 0, "\(rejected.diagnostics)")
        #expect(rejected.diagnostics.contains { $0.code == "KSWIFTK-LIB-0024" && $0.message.contains("runtime vtable reference") })
    }
}
