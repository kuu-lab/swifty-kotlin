@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation

struct TestCompilationFailure: Error, CustomStringConvertible {
    let description: String
}

private func formatDiagnostics(_ diagnostics: [Diagnostic]) -> String {
    diagnostics
        .map { $0.code + ": " + $0.message }
        .joined(separator: ", ")
}

func makeTestDriver() -> CompilerDriver {
    CompilerDriver(backendPhases: makeBackendPhases)
}

func makeTestOptions(
    moduleName: String,
    inputs: [String],
    outputPath: String,
    emit: EmitMode,
    allowDefaultStdlibLibrary: Bool = true,
    optLevel: OptimizationLevel? = nil,
    stdlibProfile: StdlibProfile = .full,
    frontendFlags: [String] = []
) -> CompilerOptions {
    CompilerOptions(
        moduleName: moduleName,
        inputs: inputs,
        outputPath: outputPath,
        emit: emit,
        target: allowDefaultStdlibLibrary ? defaultTargetTriple() : .hostDefault(),
        // JVM/Android rejects native LLVM optimization. Explicit requests still
        // reach the original validation path, including intentionally invalid O2.
        optLevel: TestOptimization.resolve(emit: emit, explicit: optLevel),
        frontendFlags: frontendFlags,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        stdlibProfile: stdlibProfile
    )
}

func assertCompilationSucceeded(
    _ result: (exitCode: Int, diagnostics: [Diagnostic]),
    context: String = "Compilation"
) throws {
    guard result.exitCode == 0 else {
        throw TestCompilationFailure(
            description: "\(context) failed. Diagnostics: " + formatDiagnostics(result.diagnostics)
        )
    }
    let errors = result.diagnostics.filter { $0.severity == .error }
    guard errors.isEmpty else {
        throw TestCompilationFailure(description: "Unexpected errors: " + formatDiagnostics(errors))
    }
}

func compileAndRunBackendExecutable(options: CompilerOptions, executable: String) throws -> CommandResult {
    try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
    return try CommandRunner.run(executable: executable, arguments: [])
}

func assertNoDiagnosticErrors(_ ctx: CompilationContext) throws {
    guard ctx.diagnostics.hasError else { return }
    throw TestCompilationFailure(
        description: "Unexpected diagnostics: " + formatDiagnostics(ctx.diagnostics.diagnostics)
    )
}

func assertKotlinCompilesToKIR(
    _ source: String,
    moduleName: String = "TestMod"
) throws {
    try withTemporaryFile(contents: source) { path in
        let fm = FileManager.default
        let outputBase = fm.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let kirPath = outputBase + ".kir"
        defer { try? fm.removeItem(atPath: kirPath) }

        let options = makeTestOptions(
            moduleName: moduleName,
            inputs: [path],
            outputPath: outputBase,
            emit: .kirDump
        )
        let result = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(result, context: "KIR compilation")

        guard fm.fileExists(atPath: kirPath) else {
            throw TestCompilationFailure(description: "KIR file not produced at " + kirPath)
        }
    }
}

func assertKotlinCompilesToObject(
    _ source: String,
    moduleName: String = "TestMod"
) throws {
    try withTemporaryFile(contents: source) { path in
        let fm = FileManager.default
        let outputBase = fm.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let objectPath = outputBase + ".o"
        defer { try? fm.removeItem(atPath: objectPath) }

        let options = makeTestOptions(
            moduleName: moduleName,
            inputs: [path],
            outputPath: outputBase,
            emit: .object
        )
        let result = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(result, context: "Object compilation")

        guard fm.fileExists(atPath: objectPath) else {
            throw TestCompilationFailure(description: "Object file not produced at " + objectPath)
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: objectPath))
        guard !data.isEmpty else {
            throw TestCompilationFailure(description: "Object file is empty")
        }
    }
}

func compileAndRunKotlin(
    _ source: String,
    expectedOutput: String,
    expectedErrorOutput: String? = nil,
    moduleName: String = "ExecTest",
    allowDefaultStdlibLibrary: Bool = true,
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    expectedStderr: String? = nil,
    requireNoCompilerDiagnostics: Bool = false,
    stdlibProfile: StdlibProfile = .full,
    frontendFlags: [String] = []
) throws {
    try compileAndRunKotlinSources(
        [source], expectedOutput: expectedOutput, expectedErrorOutput: expectedErrorOutput, moduleName: moduleName,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        optLevel: optLevel, expectedStderr: expectedStderr,
        requireNoCompilerDiagnostics: requireNoCompilerDiagnostics,
        stdlibProfile: stdlibProfile,
        frontendFlags: frontendFlags
    )
}

func compileAndRunKotlinSources(
    _ sources: [String],
    expectedOutput: String,
    expectedErrorOutput: String? = nil,
    moduleName: String,
    allowDefaultStdlibLibrary: Bool,
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    expectedStderr: String? = nil,
    requireNoCompilerDiagnostics: Bool = false,
    stdlibProfile: StdlibProfile = .full,
    frontendFlags: [String] = [],
    outputDirectory: URL = FileManager.default.temporaryDirectory
) throws {
    try withTemporaryFiles(contents: sources) { paths in
        let fm = FileManager.default
        let outputBase = outputDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { removeTestExecutable(atPath: outputBase) }

        let options = makeTestOptions(
            moduleName: moduleName,
            inputs: paths,
            outputPath: outputBase,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optLevel,
            stdlibProfile: stdlibProfile,
            frontendFlags: frontendFlags
        )
        if allowDefaultStdlibLibrary {
            guard let library = options.stdlibLibraryPath,
                  fm.fileExists(atPath: library + "/manifest.json") else {
                throw TestCompilationFailure(description: "Precompiled stdlib coverage requires an existing artifact")
            }
        } else if options.stdlibLibraryPath != nil || !options.includeStdlib {
            throw TestCompilationFailure(description: "Source-injection coverage requires bundled stdlib sources")
        }
        let result = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(result)
        if requireNoCompilerDiagnostics, !result.diagnostics.isEmpty {
            throw TestCompilationFailure(
                description: "Expected no compiler diagnostics, got: "
                    + formatDiagnostics(result.diagnostics)
            )
        }

        let runResult = try CommandRunner.run(executable: outputBase, arguments: [])
        guard runResult.exitCode == 0 else {
            throw TestCompilationFailure(
                description: "Execution failed with exit \(runResult.exitCode): \(runResult.stderr)"
            )
        }
        if let expectedStderr, runResult.stderr != expectedStderr {
            throw TestCompilationFailure(
                description: "Expected stderr \(String(reflecting: expectedStderr)) "
                    + "but got \(String(reflecting: runResult.stderr))"
            )
        }
        let normalized = runResult.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized == expectedOutput else {
            throw TestCompilationFailure(
                description: "Expected stdout \(String(reflecting: expectedOutput)) but got \(String(reflecting: normalized))"
            )
        }
        if let expectedErrorOutput {
            let normalizedError = runResult.stderr.replacingOccurrences(of: "\r\n", with: "\n")
            guard normalizedError == expectedErrorOutput else {
                throw TestCompilationFailure(
                    description: "Expected stderr \(String(reflecting: expectedErrorOutput)) but got \(String(reflecting: normalizedError))"
                )
            }
        }
    }
}
