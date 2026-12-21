#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
