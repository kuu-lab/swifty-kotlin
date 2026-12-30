@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testJavaClassDeclaredConstructorsAcrossStdlibSurfaces() throws {
        let source = """
        class A { inner class B }

        fun box(): String {
            val constructors: Array<java.lang.reflect.Constructor<*>> =
                A.B::class.java.getDeclaredConstructors()
            return if (constructors.size == 1) "OK" else "FAIL"
        }

        fun control(): String {
            A.B::class.java.desiredAssertionStatus()
            return "OK"
        }

        fun main() {
            println(box())
            println(control())
        }
        """
        let artifact = try Self.buildStdlibArtifact()
        let lanes: [(library: String?, level: OptimizationLevel)] = [
            (nil, .O0),
            (artifact, .O0),
            (artifact, .O2),
        ]
        for (library, level) in lanes {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JavaClassDeclaredConstructors",
                expected: "OK\nOK\n",
                expectEmptyStderr: true,
                optLevel: level,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false])
    func javaClassSimpleNameSupportsPropertyAndGetter(fromSource: Bool) throws {
        let source = """
        fun main() {
            println(1.javaClass.simpleName)
            println(1.javaClass.getSimpleName())
            println(Int::class.javaPrimitiveType!!.simpleName)
            println(Int::class.javaObjectType.simpleName)
            println(Int::class.javaObjectType.getSimpleName())
        }
        """
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let optimization = try #require(OptimizationLevel(rawValue: 0))

        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }

            let options = CompilerOptions(
                moduleName: "KUU3081JavaClassSimpleName",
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
            #expect(result.stdout == "int\nint\nint\nInteger\nInteger\n")
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test func testJavaClassDeclaredConstructorNoArgFromSource() throws {
        let source = """
        class Sample

        fun main() {
            Sample::class.java.getDeclaredConstructor()
            print("OK")
        }
        """
        try assertJavaClassDeclaredConstructorProgram(
            source,
            moduleName: "JavaClassDeclaredConstructorNoArgSource",
            lanes: [(nil, .O0), (nil, .O2)],
            expectedOutput: "OK"
        )
    }

    @Test func testJavaClassDeclaredConstructorNoArgFromArtifact() throws {
        let source = """
        class Sample

        fun main() {
            Sample::class.java.getDeclaredConstructor()
            print("OK")
        }
        """
        let artifact = try testStdlibArtifactPath()
        try assertJavaClassDeclaredConstructorProgram(
            source,
            moduleName: "JavaClassDeclaredConstructorNoArgArtifact",
            lanes: [(artifact, .O0), (artifact, .O2)],
            expectedOutput: "OK"
        )
    }

    @Test func testJavaClassDesiredAssertionStatusControlFromSourceAndArtifact() throws {
        let source = """
        class Sample

        fun main() {
            Sample::class.java.desiredAssertionStatus()
            print("OK")
        }
        """
        let artifact = try testStdlibArtifactPath()
        try assertJavaClassDeclaredConstructorProgram(
            source,
            moduleName: "JavaClassDesiredAssertionStatusControl",
            lanes: [(nil, .O0), (nil, .O2), (artifact, .O0), (artifact, .O2)],
            expectedOutput: "OK"
        )
    }

    @Test func testJavaClassDeclaredConstructorEnumJvmParametersFromSource() throws {
        let source = """
        enum class A(val OK: String) {
            A("OK")
        }

        fun main() {
            val constructor: java.lang.reflect.Constructor<A> =
                A::class.java.getDeclaredConstructor(String::class.java, Int::class.java, String::class.java)
            print("OK")
        }
        """
        try assertJavaClassDeclaredConstructorProgram(
            source,
            moduleName: "JavaClassDeclaredConstructorEnumSource",
            lanes: [(nil, .O0)],
            expectedOutput: "OK"
        )
    }

    @Test func testJavaClassDeclaredConstructorEnumJvmParametersFromArtifact() throws {
        let source = """
        enum class A(val OK: String) {
            A("OK")
        }

        fun main() {
            val constructor: java.lang.reflect.Constructor<A> =
                A::class.java.getDeclaredConstructor(String::class.java, Int::class.java, String::class.java)
            print("OK")
        }
        """
        let artifact = try testStdlibArtifactPath()
        try assertJavaClassDeclaredConstructorProgram(
            source,
            moduleName: "JavaClassDeclaredConstructorEnumArtifact",
            lanes: [(artifact, .O0), (artifact, .O2)],
            expectedOutput: "OK"
        )
    }
}

private func assertJavaClassDeclaredConstructorProgram(
    _ source: String,
    moduleName: String,
    lanes: [(library: String?, level: OptimizationLevel)],
    expectedOutput: String
) throws {
    let compiler = try javaClassDeclaredConstructorCompilerPath()
    for (library, level) in lanes {
        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            var compileArguments = library.map { ["--no-stdlib", "--stdlib-library", $0] }
                ?? ["--stdlib-from-source"]
            compileArguments.append(contentsOf: ["-O\(level.rawValue)", "-m", moduleName, "-o", output, path])
            do {
                _ = try CommandRunner.run(executable: compiler, arguments: compileArguments, timeout: 300)
            } catch {
                throw JavaClassDeclaredConstructorCompilationFailure(
                    compiler: compiler,
                    diagnostics: "cwd=\(FileManager.default.currentDirectoryPath)\n"
                        + "arguments=\(compileArguments)\n\(error)"
                )
            }
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == expectedOutput)
        }
    }
}

private func javaClassDeclaredConstructorCompilerPath() throws -> String {
    let fileManager = FileManager.default
    let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    var candidates: [String] = []
    if let productsDirectory = ProcessInfo.processInfo.environment["BUILT_PRODUCTS_DIR"] {
        candidates.append(URL(fileURLWithPath: productsDirectory).appendingPathComponent("kswiftc").path)
    }
    candidates.append(packageRoot.appendingPathComponent(".build/out/Products/Debug/kswiftc").path)
    candidates.append(packageRoot.appendingPathComponent(".build/debug/kswiftc").path)
    if let compiler = candidates.first(where: fileManager.isExecutableFile(atPath:)) {
        return compiler
    }
    throw JavaClassDeclaredConstructorCompilationFailure(
        compiler: candidates.joined(separator: ", "),
        diagnostics: "No executable kswiftc product was found."
    )
}

private struct JavaClassDeclaredConstructorCompilationFailure: LocalizedError {
    let compiler: String
    let diagnostics: String

    var errorDescription: String? {
        "KUU-2375 kswiftc failed at \(compiler): \(diagnostics)"
    }
}
