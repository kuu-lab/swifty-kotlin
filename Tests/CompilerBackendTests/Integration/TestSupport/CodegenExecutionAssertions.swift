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
    optLevel: OptimizationLevel = TestOptimization.defaultLevel,
    allowDefaultStdlibLibrary: Bool = true,
    stdlibLibraryPath: String? = nil,
    includeStdlib: Bool = true,
    frontendFlags: [String] = [],
    prepareTestStdlibCache: Bool = true
) throws -> CompilationContext {
    // The backend wrapper eagerly prepares stdlib even when this input opts out.
    let target = includeStdlib && prepareTestStdlibCache
        ? defaultTargetTriple()
        : CompilerTestSupport.defaultTargetTriple()
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputPath,
        emit: emit,
        target: target,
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
    return ctx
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
    defer { try? FileManager.default.removeItem(atPath: outputBase) }
    let target = includeStdlib && prepareTestStdlibCache
        ? defaultTargetTriple()
        : CompilerTestSupport.defaultTargetTriple()
    let options = CompilerOptions(
        moduleName: moduleName,
        inputs: [inputPath],
        outputPath: outputBase,
        emit: .executable,
        searchPaths: searchPaths,
        target: target,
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
#endif
