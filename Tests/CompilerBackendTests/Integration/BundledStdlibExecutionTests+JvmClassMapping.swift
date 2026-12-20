@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true], [0, 2])
    func jvmClassMappingRejectsWrongResults(fromArtifact: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let source = """
        import kotlin.reflect.KClass
        fun wrongKotlin(type: java.lang.Class<String>): KClass<Int> = type.kotlin
        fun wrongPrimitive(type: KClass<Int>): java.lang.Class<Int> = type.javaPrimitiveType
        fun wrongReceiver(value: String) = value.kotlin
        fun main() {}
        """
        try withTemporaryFile(contents: source) { path in
            let options = makeTestOptions(
                moduleName: "KUU2062InvalidMapping", inputs: [path],
                outputPath: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path,
                emit: .executable, allowDefaultStdlibLibrary: fromArtifact, optLevel: optLevel
            )
            let result = makeTestDriver().runForTesting(options: options)
            #expect(result.exitCode != 0)
            func errorLines(code: String) -> [Int] {
                result.diagnostics.compactMap { diagnostic in
                    guard diagnostic.severity == .error, diagnostic.code == code,
                          let offset = diagnostic.primaryRange?.start.offset else { return nil }
                    return source.utf8.prefix(offset).filter { $0 == 0x0A }.count + 1
                }.sorted()
            }
            // Generic type and nullability mismatches must both be rejected as
            // return-type errors, separately from the wrong-receiver error.
            #expect(errorLines(code: "KSWIFTK-SEMA-0469") == [2, 3])
            #expect(errorLines(code: "KSWIFTK-SEMA-0024") == [4])
        }
    }

    @Test(arguments: [0, 2])
    func jvmClassMappingIssue2062(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("jvm_class_mapping.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 21) + "null rejected\n",
            moduleName: "KUU2062JvmClassMapping",
            allowDefaultStdlibLibrary: true,
            optLevel: optLevel
        )
    }

    @Test
    func javaClassHandlesAreInternedForSameRuntimeType() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3274_java_class_identity.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 6),
            moduleName: "KUU3274JavaClassIdentity",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }

    @Test(arguments: [0, 2])
    func jvmClassForNameIssue2379(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2379_class_for_name.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 5),
            moduleName: "KUU2379ClassForName",
            allowDefaultStdlibLibrary: true,
            optLevel: optLevel
        )
    }

    @Test(arguments: [0, 2])
    func jvmClassMappingIssue2391(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("java_void_primitive_type.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2391JavaLangVoid",
            allowDefaultStdlibLibrary: true,
            optLevel: optLevel
        )
    }
}
