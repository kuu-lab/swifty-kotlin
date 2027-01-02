import CompilerCore

/// The JVM frontend owns the concrete driver composition. CompilerCore
/// provides only the explicit, injectable provider initializer.
public extension CompilerDriver {
    convenience init(
        backendPhases: @escaping @Sendable () -> [CompilerPhase] = { [] },
        backendPrefetch: @escaping @Sendable (CompilerOptions) -> Void = { _ in }
    ) {
        self.init(
            jvmPhaseProvider: .bundled,
            backendPhases: backendPhases,
            backendPrefetch: backendPrefetch
        )
    }
}

extension JVMPhaseProvider {
    package static var bundled: Self {
        // One lifecycle per installed provider/driver, with the existing
        // process-shared cache selected only by test runs.
        let archiveCacheSession = JVMClasspathArchiveCacheSession()
        return Self(
            preparation: { allowsCache, runtimeJarProvider in
                JVMPreparationPhase(
                    archiveCache: archiveCacheSession.cacheForRun(allowed: allowsCache),
                    runtimeJarProvider: runtimeJarProvider
                )
            },
            validation: { JVMSourceValidationPhase() },
            frontend: { JVMFrontendPhase() },
            enableClasspathCache: { archiveCacheSession.enable($0) }
        )
    }
}
