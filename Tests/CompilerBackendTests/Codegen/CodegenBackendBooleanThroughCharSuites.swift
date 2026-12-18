#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendBooleanSafeXorTests {
    @Test
    func nullableBooleanXorUnboxesReceiverBeforeIntrinsicCall() throws {
        let source = """
        fun main() {
            val t: Boolean? = true
            val f: Boolean? = false
            val n: Boolean? = null
            println(t?.xor(true))
            println(t?.xor(false))
            println(f?.xor(true))
            println(f?.xor(false))
            println(n?.xor(true))
            println(true.xor(true))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "BooleanSafeXor",
            expected: "false\ntrue\ntrue\nfalse\nnull\nfalse\n"
        )
    }
}

@Suite
struct CodegenBackendBug214PairTripleDoubleABITests {
    @Test
    func testPairAndTripleDoubleElementsSurviveSourceBackedAccessors() throws {
        let source = try diffCaseSource("bug_214_pair_double.kt")

        try assertKotlinExecutableOutput(
            source,
            moduleName: "Bug214PairTripleDoubleABI",
            expected: "1.0\n1.0\n1.0\n[1, s, 1.0]\n",
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}

@Suite
struct CodegenBackendCharArrayConcatToStringSafeCallTests {

    @Test
    func testCodegenNullableCharArrayConcatToStringThroughSafeCall() throws {
        let source = """
        fun main() {
            val chars: CharArray? = charArrayOf('h', 'i')
            val missing: CharArray? = null
            println(chars?.concatToString())
            println(missing?.concatToString())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharArrayConcatToStringSafeCall",
            expected: "hi\nnull\n"
        )
    }
}

@Suite
struct CodegenBackendCharSequenceMemberAccessTests {

    @Test
    func testCodegenCharSequenceGetSupportsStringAndStringBuilder() throws {
        let source = """
        fun main() {
            val stringValue: CharSequence = "abc"
            val builderValue: CharSequence = StringBuilder("xyz")
            println(stringValue.get(1))
            println(stringValue[2])
            println(builderValue.get(1))
            println(builderValue[2])
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharSequenceMemberAccess",
            expected:
                """
                b
                c
                y
                z
                """
                + "\n"
        )
    }
}
#endif
