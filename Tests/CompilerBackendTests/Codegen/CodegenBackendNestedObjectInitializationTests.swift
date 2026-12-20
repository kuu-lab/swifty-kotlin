#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct CodegenBackendNestedObjectInitializationTests {
    @Test
    func testNestedObjectWithoutSupertypesInitializesProperties() throws {
        _ = try testStdlibArtifactPath()
        try assertKotlinOutput(
            try diffCaseSource("nested_object_without_supertypes.kt"),
            moduleName: "KUU2042NestedObjectProperties",
            expected: "5\n",
            optLevel: OptimizationLevel.O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testNestedObjectWithoutSupertypesInitializesLazilyOnce() throws {
        _ = try testStdlibArtifactPath()
        try assertKotlinOutput(
            try diffCaseSource("nested_object_without_supertypes_lazy_init.kt"),
            moduleName: "KUU2042NestedObjectLazyInitialization",
            expected: "11\nbefore non-const\nM init\nready:5:3\nready:5:4\ntrue\nN init\n7\nOuter init\n7\nDeep init\n9\n9\nValues init\n12\n11\n12\n",
            optLevel: OptimizationLevel.O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testClassCompanionInitializesBeforeConstructorArguments() throws {
        _ = try testStdlibArtifactPath()
        try assertKotlinOutput(
            try diffCaseSource("constructor_companion_init_before_args.kt"),
            moduleName: "ConstructorCompanionInitBeforeArgs",
            expected: "OK\nCABI|CABICDI|PI|CXI\n",
            optLevel: OptimizationLevel.O0,
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
