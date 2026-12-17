@testable import CompilerCore
import Testing

@Suite
struct CodegenBackendGenericNonNullCastTests {
    @Test
    func nullAndValueCasts() throws {
        let source = try diffCaseSource("generic_nonnull_cast.kt", file: #filePath)
        let expected = "OK\nOK\nNPE\n" + String(repeating: "true\n", count: 5)
            + "NPE\ntrue\nNPE\n" + String(repeating: "true\n", count: 4)
            + "NPE\n" + String(repeating: "OK\n", count: 15)
            + "-9223372036854775808\n-9223372036854775808\nfalse\nfalse\n0\n0\n"
            + String(repeating: "true\n", count: 5)
        try assertKotlinOutput(
            source,
            moduleName: "GenericNonNullCast",
            expected: expected,
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func definitelyNonNullIntersectionCast() throws {
        let source = try diffCaseSource("definitely_nonnull_type_parameter_cast.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "DefinitelyNonNullTypeParameterCast",
            expected: "42\nOK\nNPE\nOK\nevaluations:1\nNPE\nevaluations:1\n"
        )
    }

    @Test
    func publicAsWithGenericBox() throws {
        let source = try diffCaseSource("as_with_generic.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "AsWithGenericPublic",
            expected: "OK\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }
}
