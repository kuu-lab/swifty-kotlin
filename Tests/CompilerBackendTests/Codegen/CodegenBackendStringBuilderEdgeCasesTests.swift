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

    // so the regression cannot return. `replace`/`insertRange` are omitted here
    // because they currently fail overload resolution on an *implicit* receiver
    // (even inside a plain `with(StringBuilder()) { ... }`); that is a separate
    // pre-existing Sema issue unrelated to the BUG-043 runtime `this` handle.
    @Test
    func testCodegenBuildStringReceiverMethodsUseValidThisHandle() throws {
        let source = """
        fun main() {
            println(buildString { append("x"); reverse() })
            println(buildString { append("abc"); reverse() })
            println(buildString { append("abc"); clear(); append("z") })
            println(buildString { append("abc"); deleteAt(1) })
            println(buildString { append("abc"); deleteCharAt(0) })
            println(buildString { append("abc"); setCharAt(1, 'Y') })
            println(buildString { append("abc"); set(2, 'Z') })
            println(buildString { append("abc"); append(get(1)) })
            println(buildString { append("ab"); append(capacity() > 0) })
            println(buildString { append("ab"); ensureCapacity(64); trimToSize(); append("c") })
            println(buildString { append("abcd"); setRange(1, 3, "XY") })
            println(buildString { append("abcd"); deleteRange(1, 3) })
            println(buildString { append("hello"); append(toString().length) })
            println(buildStringBuilder { append("hi"); reverse() }.toString())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "BuildStringReceiverMethodsUseValidThisHandle",
            expected:
                """
                x
                cba
                z
                ac
                bc
                aYc
                abZ
                abcb
                abtrue
                abc
                aXYd
                ad
                hello5
                ih
                """
                + "\n"
        )
    }
}
#endif
