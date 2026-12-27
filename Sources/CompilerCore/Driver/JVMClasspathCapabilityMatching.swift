extension JVMClasspathIndex {
    /// Probe the same currently exposed class view used by classpath hooks.
    /// Do not materialize lazy hierarchy entries or consult plugin registries.
    func matchesClasspathCapabilityProbe(_ probe: JVMClasspathCapabilityProbe) -> Bool {
        switch probe {
        case let .classFile(name, requiresKotlinMetadata):
            guard let info = classes[name] else { return false }
            return !requiresKotlinMetadata || info.hasKotlinMetadata
        case let .method(owner, _, _, _):
            return classes[owner]?.methods.contains(where: {
                Self.matchesClasspathCapabilityMethod($0, probe: probe)
            }) == true
        }
    }

    static func matchesClasspathCapabilityMethod(
        _ method: JVMForeignMethod, probe: JVMClasspathCapabilityProbe
    ) -> Bool {
        guard case let .method(owner, name, descriptor, isStatic) = probe,
              method.owner == owner else { return false }
        if let isStatic, method.isStatic != isStatic { return false }
        return method.name == name && method.descriptor == descriptor
    }
}
