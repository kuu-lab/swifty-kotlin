#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false])
    func javaObjectTypeMapsPrimitiveKClasses(fromSource: Bool) throws {
        let source = """
        fun main() {
            println(Int::class.javaPrimitiveType!!.canonicalName)
            println(Int::class.javaObjectType.canonicalName)
            println(Int::class.javaObjectType.simpleName)
            println(Int::class.javaObjectType.name)
            println(Int::class.javaObjectType.toString())
            println(Int::class.javaObjectType.kotlin == Int::class)
            println(String::class.javaObjectType === String::class.java)
        }
        """
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let optimization = try #require(OptimizationLevel(rawValue: 0))

        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }

            let options = CompilerOptions(
                moduleName: "KUU3324JavaObjectType",
                inputs: [input],
                outputPath: output,
                emit: .executable,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: optimization,
                includeStdlib: fromSource,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "int\njava.lang.Integer\nInteger\njava.lang.Integer\nclass java.lang.Integer\ntrue\ntrue\n")
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJvmWildcardAnnotationsAcrossStdlibSurfaces() throws {
        let source = try diffCaseSource("jvm_wildcard_annotations.kt", file: #filePath)
        let artifact = try Self.buildStdlibArtifact()
        let expected = "true\nfalse\ntrue\nkotlin.jvm.JvmWildcard\nkotlin.jvm.JvmSuppressWildcards\nvalue\n"

        for library in [nil, artifact] as [String?] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JvmWildcardAnnotations",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: .O0,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }

        try withTemporaryFile(contents: "import kotlin.jvm.JvmWildcard\n@JvmWildcard class Invalid") { input in
            let context = makeCompilationContext(
                inputs: [input],
                includeStdlib: false,
                stdlibLibraryPath: artifact,
                allowDefaultStdlibLibrary: false
            )
            do {
                try runSema(context)
            } catch {
            }
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 1, "\(errors)")
            #expect(errors.first?.code == "KSWIFTK-SEMA-ANNOTATION-TARGET")
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testOverloadedGenericCallPropagatesExpectedResultToNestedLambda(
        useArtifact: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        let artifactPath = useArtifact ? try testStdlibArtifactPath() : nil
        let source = try diffCaseSource("kuu_2299_overloaded_generic_call_implicit_it.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU2299OverloadedGenericCall",
            expected: "OK\nOK\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true,
            timeout: 10
        )
    }
}
#endif
