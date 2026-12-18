@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendStringIndexOutOfBoundsExceptionTests {
    @Test
    func testCatchConstructionThrowAndErasedTypeChecks() throws {
        let artifactPath = try testStdlibArtifactPath()
        let source = """
        fun main() {
            println(try { "abc"[5] } catch (e: StringIndexOutOfBoundsException) { "SIOOBE" })
            println(StringIndexOutOfBoundsException("x"))
            val e = try { "abc"[5]; null } catch (x: IndexOutOfBoundsException) { x }
            println(e is StringIndexOutOfBoundsException)

            val erased: Any = StringIndexOutOfBoundsException("typed")
            println(erased is StringIndexOutOfBoundsException)
            println(erased is IndexOutOfBoundsException)
            println(erased is ArrayIndexOutOfBoundsException)
            val sibling: Any = ArrayIndexOutOfBoundsException("array")
            println(sibling is StringIndexOutOfBoundsException)

            try {
                throw StringIndexOutOfBoundsException("thrown")
            } catch (e: StringIndexOutOfBoundsException) {
                println(e.message)
            }
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "StringIndexOutOfBoundsExceptionRegression",
            expected: """
            SIOOBE
            java.lang.StringIndexOutOfBoundsException: x
            true
            true
            true
            false
            false
            thrown
            """ + "\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}
