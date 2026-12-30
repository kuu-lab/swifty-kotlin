/// The aggregate CompilerCore API is currently the composition root. Keep
/// concrete JVM construction here, separate from the generic driver and its
/// injectable phase-provider contract, so an eventual facade can own this
/// initializer without reversing the JVMFrontend -> Core dependency.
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

private extension JVMPhaseProvider {
    static var bundled: Self {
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
