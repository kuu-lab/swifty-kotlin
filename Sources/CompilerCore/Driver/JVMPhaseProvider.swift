/// Per-driver factory boundary for the JVM-specific frontend phases.
/// This contract contains only phase factories and cache lifecycle inputs;
/// concrete phases are installed by the public driver composition root.
package struct JVMPhaseProvider: Sendable {
    package enum ClasspathCacheMode: Sendable {
        case perDriver
        case sharedTesting
    }

    let makePreparationPhase: @Sendable (Bool) -> CompilerPhase
    let makeValidationPhase: @Sendable () -> CompilerPhase
    let makeFrontendPhase: @Sendable () -> CompilerPhase
    let enableClasspathCache: @Sendable (ClasspathCacheMode) -> Void

    package init(
        preparation: @escaping @Sendable () -> CompilerPhase,
        validation: @escaping @Sendable () -> CompilerPhase,
        frontend: @escaping @Sendable () -> CompilerPhase
    ) {
        self.init(
            preparation: { _ in preparation() },
            validation: validation,
            frontend: frontend,
            enableClasspathCache: { _ in }
        )
    }

    package init(
        preparation: @escaping @Sendable (Bool) -> CompilerPhase,
        validation: @escaping @Sendable () -> CompilerPhase,
        frontend: @escaping @Sendable () -> CompilerPhase,
        enableClasspathCache: @escaping @Sendable (ClasspathCacheMode) -> Void
    ) {
        makePreparationPhase = preparation
        makeValidationPhase = validation
        makeFrontendPhase = frontend
        self.enableClasspathCache = enableClasspathCache
    }
}
