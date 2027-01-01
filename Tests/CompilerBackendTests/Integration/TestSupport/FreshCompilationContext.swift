@testable import CompilerCore

func makeBackendTestContext(options: CompilerOptions) -> CompilationContext {
    CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
}

/// Physical, stdlib-free source/imported fixtures use the same provider/consumer identity and frontend phases.
func makeOrdinaryResolutionFixtureContext(_ inputs: [String], emit: EmitMode = .kirDump,
             output: String = "/unused", search: [String] = []) throws -> CompilationContext {
    let ctx = CompilationContext(
        options: CompilerOptions(moduleName: emit == .library ? "Provider" : "Consumer",
            inputs: inputs, outputPath: output, emit: emit, searchPaths: search,
            target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false),
        sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
    )
    for phase: CompilerPhase in [LoadSourcesPhase(), LexPhase(), ParsePhase(), BuildASTPhase(), SemaPhase()] {
        try phase.run(ctx)
    }
    return ctx
}
