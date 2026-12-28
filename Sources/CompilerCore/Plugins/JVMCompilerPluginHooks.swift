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

/// One exact child/parent/signature rewrite. Binary names are retained until
/// the classpath renderer formats the existing Kotlin constructor reference.
struct JVMClasspathSuperclassRewriteRule: Equatable, Sendable {
    let parent: String
    let child: String
    let requiredSignatureFragment: String
    let typeArguments: [String]
}

/// A plugin-owned synthetic source slot. The state value is always a FileID,
/// local to one JVMClasspathIndex and never shared across compilations.
struct JVMPluginFileStateKey: Hashable, Sendable {
    let pluginID: String
    let declaration: String
}

/// Only the two migrated framework exclusions and superclass rewrites are dispatched here. Keep this
/// independent of the dynamic plugin registry until classpath hook lifecycle
/// integration can preserve its existing authorization and per-context state.
enum JVMFrameworkClasspathExposureRules {
    private static let plugins: [any CompilerPlugin] = [GlancePlugin(), WorkManagerPlugin()]

    static let ordered: [JVMClasspathExposureRule] = plugins.flatMap { $0.jvmClasspathExposureRules }

    static let superclassRewrites: [JVMClasspathSuperclassRewriteRule] =
        plugins.flatMap { $0.jvmClasspathSuperclassRewriteRules }
}
