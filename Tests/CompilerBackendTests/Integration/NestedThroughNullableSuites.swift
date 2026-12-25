@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct NestedBlockLocalFunctionExecutionTests {
    @Test(arguments: [false, true], [0, 2])
    func upstreamAndNestedBlockCasesExecute(useArtifact: Bool, optimization: Int) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            diffCaseSource("kuu_2247_nested_block_local_functions.kt", file: #filePath),
            expectedOutput: "OK\nOK\nOK\nwhile\nfor\nlambda\ninnerouter\n",
            moduleName: "KUU2247NestedBlockLocalFunctions",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct NullableReferenceBackedValueClassTests {
    @Test(arguments: [0, 2])
    func nullableReferenceFieldReadsPreservePayload(optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("value_class_nullable_reference_field.kt", file: #filePath),
            expectedOutput: "shared\ntrue\nfalse\nshared\ntrue\ntrue\nshared\ntrue\ntrue\ntrue\nnull\nfalse\ntrue\nshared\ntrue\n",
            moduleName: "NullableReferenceBackedValueClass",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
