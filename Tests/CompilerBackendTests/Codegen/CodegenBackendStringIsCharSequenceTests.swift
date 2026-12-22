#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendStringIsCharSequenceTests {

    @Test
    func testCodegenRuntimeBuiltStringIsNotUnrelatedNominalType() throws {
        let source = """
        interface Marker

        class Impl : Marker

        fun main() {
            val concatenated = "he" + "llo"
            println(concatenated is Marker)
            println(concatenated is List<*>)
            println(Impl() is CharSequence)
            println(1 is CharSequence)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RuntimeBuiltStringIsNotUnrelatedNominalType",
            expected:
                """
                false
                false
                false
                false
                """
                + "\n"
        )
    }

}
#endif
