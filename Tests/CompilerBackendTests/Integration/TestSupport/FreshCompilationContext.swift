@testable import CompilerCore

func makeBackendTestContext(options: CompilerOptions) -> CompilationContext {
    CompilationContext(
        options: options,
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
}
