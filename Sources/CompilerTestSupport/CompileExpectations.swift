#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

struct ExpectedDiagnostic: Sendable {
    var severity: DiagnosticSeverity?
    var code: String?
    var messageContains: String?
    var count: Int
    var atLeast: Bool

    init(
        severity: DiagnosticSeverity? = nil,
        code: String? = nil,
        messageContains: String? = nil,
        count: Int = 1,
        atLeast: Bool = false
    ) {
        self.severity = severity
        self.code = code
        self.messageContains = messageContains
        self.count = count
        self.atLeast = atLeast
    }

    static func error(
        _ code: String? = nil,
        containing message: String? = nil,
        count: Int = 1,
        atLeast: Bool = false
    ) -> ExpectedDiagnostic {
        ExpectedDiagnostic(severity: .error, code: code, messageContains: message, count: count, atLeast: atLeast)
    }

    static func warning(
        _ code: String? = nil,
        containing message: String? = nil,
        count: Int = 1,
        atLeast: Bool = false
    ) -> ExpectedDiagnostic {
        ExpectedDiagnostic(severity: .warning, code: code, messageContains: message, count: count, atLeast: atLeast)
    }

    static func anySeverity(
        _ code: String? = nil,
        containing message: String? = nil,
        count: Int = 1,
        atLeast: Bool = false
    ) -> ExpectedDiagnostic {
        ExpectedDiagnostic(severity: nil, code: code, messageContains: message, count: count, atLeast: atLeast)
    }

    func matches(_ diagnostic: Diagnostic) -> Bool {
        if let severity, diagnostic.severity != severity { return false }
        if let code, diagnostic.code != code { return false }
        if let messageContains, !diagnostic.message.contains(messageContains) { return false }
        return true
    }
}

private func describe(_ expectation: ExpectedDiagnostic) -> String {
    var parts: [String] = []
    if let severity = expectation.severity {
        parts.append("severity=\(severity)")
    } else {
        parts.append("severity=any")
    }
    if let code = expectation.code {
        parts.append("code=\(code)")
    }
    if let message = expectation.messageContains {
        parts.append("message~\"\(message)\"")
    }
    parts.append(expectation.atLeast ? "count>=\(expectation.count)" : "count=\(expectation.count)")
    return parts.joined(separator: " ")
}

private func describeAll(_ diagnostics: [Diagnostic]) -> String {
    diagnostics
        .map { "\($0.severity) \($0.code): \($0.message)" }
        .joined(separator: " | ")
}

func assertExpectedDiagnostics(
    _ expected: [ExpectedDiagnostic],
    in diagnostics: [Diagnostic],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    for expectation in expected {
        let matches = diagnostics.filter(expectation.matches)
        let countMatches = expectation.atLeast ? matches.count >= expectation.count : matches.count == expectation.count
        #expect(
            countMatches,
            "Expected \(expectation.atLeast ? "at least " : "")\(expectation.count) diagnostic(s) matching \(describe(expectation)), got \(matches.count). All diagnostics: \(describeAll(diagnostics))",
            sourceLocation: sourceLocation
        )
    }
    // Lower-bound expectations model legacy presence assertions. Keep them
    // non-exclusive: exact-count expectations remain strict, while atLeast
    // migrations do not reject additional cascading diagnostics the original
    // test did not inspect.
    if !expected.contains(where: \.atLeast) {
        let unexpectedErrors = diagnostics.filter { diagnostic in
            diagnostic.severity == .error && !expected.contains { $0.matches(diagnostic) }
        }
        #expect(
            unexpectedErrors.isEmpty,
            "Unexpected error diagnostic(s) not covered by expectations: \(describeAll(unexpectedErrors)). All diagnostics: \(describeAll(diagnostics))",
            sourceLocation: sourceLocation
        )
    }
}

func assertExpectedDiagnostics(
    _ expected: [ExpectedDiagnostic],
    in ctx: CompilationContext,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    assertExpectedDiagnostics(expected, in: ctx.diagnostics.diagnostics, sourceLocation: sourceLocation)
}

extension CompilationContext {
    func symbol(_ fqName: String) -> SymbolID? {
        let components = fqName.split(separator: ".").map { interner.intern(String($0)) }
        return sema?.symbols.lookup(fqName: components)
    }

    func inputPath(_ index: Int = 0) -> String {
        options.inputs[index]
    }

    var errorDiagnostics: [Diagnostic] {
        diagnostics.diagnostics.filter { $0.severity == .error }
    }

    var warningDiagnostics: [Diagnostic] {
        diagnostics.diagnostics.filter { $0.severity == .warning }
    }

    func diagnosticsWithCode(
        _ code: String,
        severity: DiagnosticSeverity? = nil
    ) -> [Diagnostic] {
        diagnostics.diagnostics.filter {
            $0.code == code && (severity == nil || $0.severity == severity)
        }
    }
}

private let testSemaTimingEnabled = ProcessInfo.processInfo.environment["KSWIFTK_TEST_SEMA_TIMING"] == "1"

private enum CompileThrough {
    case sema
    case kir
    case lowering
}

private func compileContext(
    from sources: [String],
    through phase: CompileThrough,
    expecting expected: [ExpectedDiagnostic],
    moduleName: String,
    emit: EmitMode,
    frontendFlags: [String],
    includeStdlib: Bool,
    bundledStdlibFiles: [String] = [],
    stdlibLibraryPath: String?,
    allowDefaultStdlibLibrary: Bool,
    checkBundledBodies: Bool = false,
    sourceLocation: Testing.SourceLocation
) throws -> CompilationContext {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    let fakePaths = sources.indices.map {
        directory.appendingPathComponent("input\($0).kt").path
    }
    // Do not add a frontend flag: flags would make the source snapshot
    // ineligible and change the very behavior being measured.
    let timing = testSemaTimingEnabled ? PhaseTimer() : nil
    timing?.beginPhase("TestSema.context")
    defer { timing?.printSummary() }
    let ctx: CompilationContext
    if bundledStdlibFiles.isEmpty {
        ctx = makeCompilationContext(
            inputs: fakePaths,
            moduleName: moduleName,
            emit: emit,
            frontendFlags: frontendFlags,
            includeStdlib: includeStdlib,
            stdlibLibraryPath: stdlibLibraryPath,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            reuseBundledStdlib: true,
            skipsDeclaredBundledBodies: phase == .sema && !checkBundledBodies,
            timing: timing
        )
    } else {
        guard !includeStdlib, stdlibLibraryPath == nil, !allowDefaultStdlibLibrary else {
            throw ScopedBundledStdlibError.mixedStdlibConfiguration
        }
        ctx = try makeCompilationContext(
            inputs: fakePaths, bundledStdlibFiles: bundledStdlibFiles,
            moduleName: moduleName, emit: emit, frontendFlags: frontendFlags, timing: timing
        )
    }
    for (path, source) in zip(fakePaths, sources) {
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
    }
    timing?.endPhase()
    switch phase {
    case .sema:
        try runSema(ctx, timing: timing)
    case .kir:
        try runToKIR(ctx, timing: timing)
    case .lowering:
        try runToLowering(ctx, timing: timing)
    }
    assertExpectedDiagnostics(expected, in: ctx, sourceLocation: sourceLocation)
    return ctx
}

func semaContext(
    from source: String,
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    bundledStdlibFiles: [String] = [],
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    checkBundledBodies: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: [source],
        through: .sema,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        bundledStdlibFiles: bundledStdlibFiles,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        checkBundledBodies: checkBundledBodies,
        sourceLocation: sourceLocation
    )
}

func semaContext(
    from sources: [String],
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    bundledStdlibFiles: [String] = [],
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    checkBundledBodies: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: sources,
        through: .sema,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        bundledStdlibFiles: bundledStdlibFiles,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        checkBundledBodies: checkBundledBodies,
        sourceLocation: sourceLocation
    )
}

func kirContext(
    from source: String,
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    bundledStdlibFiles: [String] = [],
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: [source],
        through: .kir,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        bundledStdlibFiles: bundledStdlibFiles,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        sourceLocation: sourceLocation
    )
}

func kirContext(
    from sources: [String],
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    bundledStdlibFiles: [String] = [],
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: sources,
        through: .kir,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        bundledStdlibFiles: bundledStdlibFiles,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        sourceLocation: sourceLocation
    )
}

func loweringContext(
    from source: String,
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: [source],
        through: .lowering,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        sourceLocation: sourceLocation
    )
}

func loweringContext(
    from sources: [String],
    expecting expected: [ExpectedDiagnostic] = [],
    moduleName: String = "TestModule",
    emit: EmitMode = .kirDump,
    frontendFlags: [String] = [],
    includeStdlib: Bool = false,
    stdlibLibraryPath: String? = nil,
    allowDefaultStdlibLibrary: Bool = false,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> CompilationContext {
    try compileContext(
        from: sources,
        through: .lowering,
        expecting: expected,
        moduleName: moduleName,
        emit: emit,
        frontendFlags: frontendFlags,
        includeStdlib: includeStdlib,
        stdlibLibraryPath: stdlibLibraryPath,
        allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
        sourceLocation: sourceLocation
    )
}

#endif
