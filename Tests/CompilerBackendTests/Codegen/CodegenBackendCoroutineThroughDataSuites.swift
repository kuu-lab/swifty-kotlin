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

#endif
