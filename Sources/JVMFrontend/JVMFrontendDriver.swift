import CompilerCore

/// Composition surface for package clients. The public CompilerCore initializer
/// remains source-compatible; both routes use the same per-driver provider.
package enum JVMFrontendDriver {
    package static func makeDriver(
        backendPhases: @escaping @Sendable () -> [CompilerPhase] = { [] },
        backendPrefetch: @escaping @Sendable (CompilerOptions) -> Void = { _ in }
    ) -> CompilerDriver {
        CompilerDriver(
            jvmPhaseProvider: .bundled,
            backendPhases: backendPhases,
            backendPrefetch: backendPrefetch
        )
    }

    /// The runtime library's source frontend is a JVM request, not an emitter
    /// responsibility. Backend clients consume only its checked program.
    package static func runtimeOptions(for application: CompilerOptions, moduleName: String) -> CompilerOptions {
        CompilerOptions(
            moduleName: moduleName, inputs: [], outputPath: application.outputPath, emit: .jvmJar,
            target: application.target, stdlibOnly: true, jvmTarget: application.jvmTarget
        )
    }

    package enum RuntimeProgramResult {
        case program(JVMProgram)
        case failure(String)
    }

    package static func compileRuntime(options: CompilerOptions) -> RuntimeProgramResult {
        let result = makeDriver().runFrontend(options: options)
        guard !result.context.diagnostics.hasError, let program = result.context.jvmProgram else {
            let errors = result.diagnostics.filter { $0.severity == .error }
            let message = errors.map { "\($0.code): \($0.message)" }.joined(separator: "\n")
            return .failure(message.isEmpty ? "No JVM program was generated." : message)
        }
        return .program(program)
    }
}
