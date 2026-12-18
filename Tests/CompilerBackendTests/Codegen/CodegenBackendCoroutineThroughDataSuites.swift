#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendCoroutineCancellationEdgeCasesTests {


    @Test func testTimeoutOrNullUnitResultPreservesNullFromStdlibSource() throws {
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            println(withTimeoutOrNull(1) { delay(5000) })
            val expired = withTimeoutOrNull(1L) { delay(5000) }
            println(expired == null)
            val erased: Any? = expired
            println(erased)
            println("result=$expired")
            println(withTimeoutOrNull(5000) { delay(1) })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "TimeoutOrNullUnitBoxingSource",
            expected: """
            null
            true
            null
            result=null
            kotlin.Unit

            """,
            allowDefaultStdlibLibrary: false
        )
    }


}

@Suite
struct CodegenBackendCustomCollectionIsEmptyTests {
    @Test
    func testCodegenCustomAbstractCollectionIsEmptyUsesItableDispatch() throws {
        let source = """
        class CustomCollection : AbstractCollection<String?>() {
            override val size: Int get() = 1
            override fun iterator(): Iterator<String?> = emptyList<String?>().iterator()
        }

        fun collectionIsEmpty(value: Collection<String?>): Boolean = value.isEmpty()

        fun main() {
            println(collectionIsEmpty(CustomCollection()))
        }
        """

        try assertKotlinOutput(source, moduleName: "CustomCollectionIsEmpty", expected: "false\n")
    }
}

@Suite
struct CodegenBackendDataClassDoubleHashTests {
    @Test
    func testSynthesizedDoubleHashPreservesSignedZeroAndCanonicalNaN() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = root.appendingPathComponent("Tests/SharedFixtures/Kotlin/data_class_double_hash_signed_zero.kt")
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("data-class-double-hash-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: output) }
        let ctx = try runCodegenPipeline(
            inputPath: source.path, moduleName: "DataClassDoubleHash", outputPath: output
        )
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.stdout == """
        0
        -2147483648
        true
        true
        1073217536
        -1073479680
        -2147483641
        2146959360
        true
        true
        3
        true
        true
        """ + "\n")
    }
}
#endif
