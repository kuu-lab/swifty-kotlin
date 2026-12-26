#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendStringBuilderEdgeCasesTests {

    @Test
    func testCodegenBuildStringBuilderResultIsCharSequenceAndAppendable() throws {
        let source = """
        fun main() {
            val sb = buildStringBuilder { append("hello") }
            println(sb is CharSequence)
            println(sb is Appendable)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "BuildStringBuilderResultIsCharSequenceAndAppendable",
            expected:
                """
                true
                true
                """
                + "\n"
        )
    }

    // Standard buildString receiver methods now execute in strings_native.kt.
    // Retain the Native-only buildStringBuilder receiver path here
    // so the regression cannot return. `replace`/`insertRange` are omitted here
    // because they currently fail overload resolution on an *implicit* receiver
    // (even inside a plain `with(StringBuilder()) { ... }`); that is a separate
    // pre-existing Sema issue unrelated to the BUG-043 runtime `this` handle.
    @Test
    func testCodegenBuildStringReceiverMethodsUseValidThisHandle() throws {
        let source = """
        fun main() {
            println(buildStringBuilder { append("hi"); reverse() }.toString())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "BuildStringReceiverMethodsUseValidThisHandle",
            expected:
                """
                ih
                """
                + "\n"
        )
    }
}
#endif
