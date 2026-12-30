#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

func runCodegenPipeline(
    inputPath: String,
    moduleName: String,
    emit: EmitMode = .executable,
    outputPath: String,
    irFlags: [String] = [],
    optLevel: OptimizationLevel? = nil,
    allowDefaultStdlibLibrary: Bool = true,
    stdlibLibraryPath: String? = nil,
    includeStdlib: Bool = true,
    frontendFlags: [String] = [],
    prepareTestStdlibCache: Bool = true,
    expectsDiagnosticErrors: Bool = false
) throws -> CompilationContext {
    prepareSelectedTestStdlib(
        emit: emit,
        includeStdlib: includeStdlib,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        stdlibLibraryPath: stdlibLibraryPath,
        prepareTestStdlibCache: prepareTestStdlibCache
    )
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputPath,
        emit: emit,
        target: CompilerTestSupport.defaultTargetTriple(),
        optLevel: TestOptimization.resolve(emit: emit, explicit: optLevel),
        frontendFlags: frontendFlags,
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
    )
    let ctx = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
    try runToKIR(ctx)
    try checkEarlyDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    try LoweringPhase().run(ctx)
    if emit == .kirDump {
        guard let kir = ctx.kir else {
            throw CompilerPipelineError.invalidInput("KIR not available for dump.")
        }
        let path = outputPath + ".kir"
        let dump = kir.dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
        try dump.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    } else {
        try CodegenPhase().run(ctx)
    }
    try checkFinalDiagnostics(ctx, expectsDiagnosticErrors: expectsDiagnosticErrors)
    return ctx
}

func removeTestExecutable(atPath path: String) {
    for suffix in ["", ".o", ".o.objects"] {
        try? FileManager.default.removeItem(atPath: path + suffix)
    }
}

func assertKotlinOutput(
    _ source: String,
    moduleName: String,
    expected: String,
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    includeStdlib: Bool = true,
    allowDefaultStdlibLibrary: Bool = true,
    prepareTestStdlibCache: Bool = true,
    frontendFlags: [String] = [],
    stdlibLibraryPath: String? = nil,
    irFlags: [String] = [],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws {
    try withTemporaryFile(contents: source) { path in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { removeTestExecutable(atPath: outputBase) }
        let ctx = try runCodegenPipeline(
            inputPath: path,
            moduleName: moduleName,
            emit: .executable,
            outputPath: outputBase,
            irFlags: irFlags,
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            stdlibLibraryPath: stdlibLibraryPath,
            includeStdlib: includeStdlib,
            frontendFlags: frontendFlags,
            prepareTestStdlibCache: prepareTestStdlibCache
        )
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        let normalizedStdout = result.stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
        #expect(normalizedStdout == expected, sourceLocation: sourceLocation)
    }
}

func runKotlinExecutable(
    inputPath: String,
    moduleName: String = "TestModule",
    searchPaths: [String] = [],
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = true,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = true,
    prepareTestStdlibCache: Bool = true,
    requireNoDiagnosticErrors: Bool = false,
    timeout: TimeInterval = 120
) throws -> CommandResult {
    let outputBase = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).path
    defer { removeTestExecutable(atPath: outputBase) }
    prepareSelectedTestStdlib(
        emit: .executable,
        includeStdlib: includeStdlib,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        stdlibLibraryPath: stdlibLibraryPath,
        prepareTestStdlibCache: prepareTestStdlibCache
    )
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputBase,
        emit: .executable,
        searchPaths: searchPaths,
        target: CompilerTestSupport.defaultTargetTriple(),
        optLevel: optLevel,
        frontendFlags: frontendFlags,
        irFlags: irFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
    )
    let ctx = CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
    try runToKIR(ctx)
    if requireNoDiagnosticErrors {
        try assertNoDiagnosticErrors(ctx)
    }
    try LoweringPhase().run(ctx)
    try CodegenPhase().run(ctx)
    if requireNoDiagnosticErrors {
        try assertNoDiagnosticErrors(ctx)
    }
    try LinkPhase().run(ctx)
    let run = try CommandRunner.run(executable: outputBase, arguments: [], timeout: timeout)
    return CommandResult(
        exitCode: run.exitCode,
        stdout: run.stdout.replacingOccurrences(of: "\r\n", with: "\n"),
        stderr: run.stderr
    )
}

func runKotlinExecutable(
    _ source: String,
    moduleName: String = "TestModule",
    searchPaths: [String] = [],
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = true,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = true,
    prepareTestStdlibCache: Bool = true,
    requireNoDiagnosticErrors: Bool = false,
    timeout: TimeInterval = 120
) throws -> CommandResult {
    var result: CommandResult?
    try withTemporaryFile(contents: source) { path in
        result = try runKotlinExecutable(
            inputPath: path,
            moduleName: moduleName,
            searchPaths: searchPaths,
            optLevel: optLevel,
            irFlags: irFlags,
            frontendFlags: frontendFlags,
            includeStdlib: includeStdlib,
            stdlibLibraryPath: stdlibLibraryPath,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            prepareTestStdlibCache: prepareTestStdlibCache,
            requireNoDiagnosticErrors: requireNoDiagnosticErrors,
            timeout: timeout
        )
    }
    return try requireTestValue(result, "Kotlin executable did not run")
}

func assertKotlinExecutableOutput(
    inputPath: String,
    moduleName: String = "TestModule",
    expected: String,
    expectEmptyStderr: Bool = false,
    searchPaths: [String] = [],
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = true,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = true,
    prepareTestStdlibCache: Bool = true,
    requireNoDiagnosticErrors: Bool = false,
    timeout: TimeInterval = 120,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws {
    let result = try runKotlinExecutable(
        inputPath: inputPath,
        moduleName: moduleName,
        searchPaths: searchPaths,
        optLevel: optLevel,
        irFlags: irFlags,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        prepareTestStdlibCache: prepareTestStdlibCache,
        requireNoDiagnosticErrors: requireNoDiagnosticErrors,
        timeout: timeout
    )
    #expect(result.stdout == expected, sourceLocation: sourceLocation)
    if expectEmptyStderr {
        #expect(result.stderr.isEmpty, "\(result.stderr)", sourceLocation: sourceLocation)
    }
}

func assertKotlinExecutableOutput(
    _ source: String,
    moduleName: String = "TestModule",
    expected: String,
    expectEmptyStderr: Bool = false,
    searchPaths: [String] = [],
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    irFlags: [String] = [],
    frontendFlags: [String] = [],
    includeStdlib: Bool = true,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = true,
    prepareTestStdlibCache: Bool = true,
    requireNoDiagnosticErrors: Bool = false,
    timeout: TimeInterval = 120,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws {
    let result = try runKotlinExecutable(
        source,
        moduleName: moduleName,
        searchPaths: searchPaths,
        optLevel: optLevel,
        irFlags: irFlags,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        prepareTestStdlibCache: prepareTestStdlibCache,
        requireNoDiagnosticErrors: requireNoDiagnosticErrors,
        timeout: timeout
    )
    #expect(result.stdout == expected, sourceLocation: sourceLocation)
    if expectEmptyStderr {
        #expect(result.stderr.isEmpty, "\(result.stderr)", sourceLocation: sourceLocation)
    }
}

@Suite
struct CodegenSharedStdlibPreparationTests {
    @Test
    func preparesOnlyWhenThePipelineCanUseTheSharedArtifact() {
        func preparations(
            emit: EmitMode = .executable,
            includeStdlib: Bool = true,
            allowDefault: Bool = true,
            explicitPath: String? = nil,
            prepareCache: Bool = true,
            stdlibOnly: Bool = false
        ) -> Int {
            var count = 0
            prepareSelectedTestStdlib(
                emit: emit,
                includeStdlib: includeStdlib,
                allowDefaultStdlibLibrary: allowDefault,
                stdlibLibraryPath: explicitPath,
                stdlibOnly: stdlibOnly,
                prepareTestStdlibCache: prepareCache
            ) { count += 1 }
            return count
        }

        #expect(preparations() == 1)
        #expect(preparations(emit: .kirDump) == 1)
        #expect(preparations(includeStdlib: false) == 0)
        #expect(preparations(allowDefault: false) == 0)
        #expect(preparations(explicitPath: "/explicit.kklib") == 0)
        #expect(preparations(emit: .jvmJar) == 0)
        #expect(preparations(prepareCache: false) == 0)
        #expect(preparations(emit: .library) == 1)
        #expect(preparations(emit: .library, stdlibOnly: true) == 0)
    }
}

#endif
