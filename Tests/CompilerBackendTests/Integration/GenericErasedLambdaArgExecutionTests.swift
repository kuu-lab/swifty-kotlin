import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct GenericErasedLambdaArgExecutionTests {
    @Test
    func nullableStringThroughImportedInlineBody() throws {
        TestStdlibCache.shared.prepare()
        let source = try diffCaseSource("kotlin_test_null.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "present\n7\nExpected value to be null, but was: <value>.\ncustom. Expected value to be not null.\n. Expected value to be null, but was: <1>.\n0\nlazy null message. Expected value to be null, but was: <value>.\n1\nblock\n1\ndeprecated failure. Expected value to be not null.\n1\n",
            moduleName: "NullableStringImportedInline",
            allowDefaultStdlibLibrary: true,
            optLevel: OptimizationLevel.O0
        )
    }
}
