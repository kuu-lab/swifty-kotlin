#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu2643ActualReadLineStrictUsesImportedJvmClasspathApi() throws {
        try withWorkspace { root in
            let repository = kuu2643RepositoryRoot()
            let support = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/KUU2643")
            let apiJar = try kuu2643JvmApiJar(root: root, support: support)
            let implementation = try kuu2643ReadLineStrictDeclaration(repository: repository)
                .replacingOccurrences(of: "readLineStrict", with: "readLineStrictActual")
                .replacingOccurrences(of: "package kotlinx.io\n", with: "package kotlinx.io\nclass EOFException : RuntimeException()\n\n")
            let artifact = try m22Build(
                root: root,
                sources: [("kotlinx/io/ReadLineStrict.kt", implementation)],
                name: "read-line-strict-classpath-classes",
                mode: .jvmClass,
                classpath: [apiJar.path]
            )
            try #require(artifact.1 == 0, "\(artifact.2.map(\.message))")

            let harness = support.appendingPathComponent("ReadLineStrictClasspathHarness.java")
            let harnessClasses = root.appendingPathComponent("classpath-harness-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: harnessClasses, withIntermediateDirectories: true)
            _ = try jvmTool(
                "javac",
                ["--release", "8", "-classpath", artifact.0.path + ":" + apiJar.path,
                 "-d", harnessClasses.path, harness.path],
                root: root
            )
            let execution = try java([
                "-cp", harnessClasses.path + ":" + artifact.0.path + ":" + apiJar.path + ":" + (try m11Runtime()),
                "ReadLineStrictClasspathHarness"
            ])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "KUU-2643 imported JVM classpath PASS\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func kuu2643ActualReadLineStrictCompilesAndRunsWithItsDefaultBridge() throws {
        try withWorkspace { root in
            let repository = kuu2643RepositoryRoot()
            let support = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/KUU2643")
            let classes = root.appendingPathComponent("support-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)

            let supportSource = try String(contentsOf: support.appendingPathComponent("Source.kt"), encoding: .utf8)
            let implementation = try kuu2643ReadLineStrictDeclaration(repository: repository)
            let artifact = try m22Build(
                root: root,
                sources: [("kotlinx/io/Source.kt", supportSource), ("kotlinx/io/Utf8.kt", implementation)],
                name: "read-line-strict-classes",
                mode: .jvmClass
            )
            try #require(artifact.1 == 0, "\(artifact.2.map(\.message))")
            let classFile = try Data(contentsOf: artifact.0.appendingPathComponent("kotlinx/io/Utf8Kt.class"))
            #expect(Array(classFile.prefix(4)) == [0xCA, 0xFE, 0xBA, 0xBE])

            let abi = try jvmTool("javap", ["-p", "-s", "-classpath", artifact.0.path, "kotlinx.io.Utf8Kt"], root: root)
            #expect(abi.stdout.contains("readLineStrict$default"))
            #expect(abi.stdout.contains("(Lkotlinx/io/Source;JILjava/lang/Object;)Ljava/lang/String;"))

            let javaHarness = support.appendingPathComponent("ReadLineStrictHarness.java")
            _ = try jvmTool(
                "javac",
                ["--release", "8", "-classpath", artifact.0.path, "-d", classes.path,
                 javaHarness.path],
                root: root
            )
            let execution = try java(["-cp", classes.path + ":" + artifact.0.path, "ReadLineStrictHarness"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "KUU-2643 actual Source.readLineStrict PASS\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

private func kuu2643JvmApiJar(root: URL, support: URL) throws -> URL {
    let apiSources = support.appendingPathComponent("JvmApi", isDirectory: true)
    let classes = root.appendingPathComponent("jvm-api-classes", isDirectory: true)
    try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
    let javaFiles = ["Buffer.java", "Source.java"]
        .map { apiSources.appendingPathComponent($0).path }
    let javac = try JVMBackendTests().jvmTool(
        "javac", ["--release", "8", "-d", classes.path] + javaFiles, root: root
    )
    try #require(javac.exitCode == 0, "\(javac.stderr)")
    // Compile real Kotlin extensions so the imported facade has receiver and
    // function metadata. The Java harness keeps its physical ABI checks.
    let kotlinFiles = ["Sources.kt", "Utf8.kt"].map { apiSources.appendingPathComponent($0).path }
    let kotlinc = try JVMBackendTests().jvmTool(
        "kotlinc", ["-classpath", classes.path, "-jvm-target", "1.8", "-d", classes.path] + kotlinFiles,
        root: root
    )
    try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
    let jar = root.appendingPathComponent("kotlinx-io-api.jar")
    let packaged = try JVMBackendTests().jvmTool("jar", ["cf", jar.path, "-C", classes.path, "."], root: root)
    try #require(packaged.exitCode == 0, "\(packaged.stderr)")
    return jar
}

private func kuu2643RepositoryRoot(file: StaticString = #filePath) -> URL {
    var root = URL(fileURLWithPath: file.description)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    return root
}

private func kuu2643ReadLineStrictDeclaration(repository: URL) throws -> String {
    let path = repository.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlinx/io/Utf8.kt")
    let source = try String(contentsOf: path, encoding: .utf8)
    let declarationStart = try #require(source.range(of: "public fun Source.readLineStrict(limit: Long = Long.MAX_VALUE): String {"))
    // The function closes at column zero; surrounding commentary and the
    // following declaration are not part of its source contract.
    let declarationEnd = try #require(source.range(of: "\n}\n", range: declarationStart.upperBound..<source.endIndex))
    let declaration = source[declarationStart.lowerBound..<declarationEnd.upperBound].trimmingCharacters(in: .whitespacesAndNewlines)
    return "package kotlinx.io\n\n\(declaration)\n"
}
#endif
