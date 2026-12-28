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
