/// Classfile-level facts a JVM plugin can require before its framework hooks
/// are enabled. A future classpath adapter supplies the lookup implementation;
/// no registry, classpath or backend model is exposed to the declaration.
enum JVMClasspathCapabilityProbe: Equatable, Sendable {
    case classFile(name: String, requiresKotlinMetadata: Bool)
    case method(owner: String, name: String, descriptor: String, isStatic: Bool?)
}

/// Each capability requires every declared probe, in source order. An empty
/// probe list does not activate a capability accidentally.
struct JVMClasspathCapability: Equatable, Sendable {
    let id: String
    let requiredProbes: [JVMClasspathCapabilityProbe]

    func isAvailable(using matches: (JVMClasspathCapabilityProbe) -> Bool) -> Bool {
        !requiredProbes.isEmpty && requiredProbes.allSatisfy(matches)
    }
}

/// A stateless, ordered classpath exclusion. A method probe must match the
/// original descriptor and any explicit owner/static/metadata requirements.
struct JVMClasspathExposureRule: Equatable, Sendable {
    let methodProbe: JVMClasspathCapabilityProbe
    let requiresKotlinMetadata: Bool
}

/// Only the two migrated framework exclusions are dispatched here. Keep this
/// independent of the dynamic plugin registry until classpath hook lifecycle
/// integration can preserve its existing authorization and per-context state.
enum JVMFrameworkClasspathExposureRules {
    static let ordered: [JVMClasspathExposureRule] = {
        let plugins: [any CompilerPlugin] = [GlancePlugin(), WorkManagerPlugin()]
        return plugins.flatMap { $0.jvmClasspathExposureRules }
    }()
}
