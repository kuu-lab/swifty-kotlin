extension JVMClasspathIndex {
    /// Probe the same currently exposed class view used by classpath hooks.
    /// Do not materialize lazy hierarchy entries or consult plugin registries.
    func matchesClasspathCapabilityProbe(_ probe: JVMClasspathCapabilityProbe) -> Bool {
        switch probe {
        case let .classFile(name, _):
            guard let info = classes[name] else { return false }
            return Self.matchesClasspathCapabilityClass(info, name: name, probe: probe)
        case let .method(owner, _, _, _):
            return classes[owner]?.methods.contains(where: {
                Self.matchesClasspathCapabilityMethod($0, probe: probe)
            }) == true
        }
    }

    /// Apply only the declared framework exclusions, preserving their order.
    func isExcludedByFrameworkClasspathRules(_ method: JVMForeignMethod) -> Bool {
        let hasKotlinMetadata = classes[method.owner]?.hasKotlinMetadata == true
        return JVMFrameworkClasspathExposureRules.ordered.contains { rule in
            if rule.requiresKotlinMetadata, !hasKotlinMetadata { return false }
            return Self.matchesClasspathCapabilityMethod(method, probe: rule.methodProbe)
        } || JVMFrameworkClasspathExposureRules.excludesPlannerOwnedMethod(method, hasKotlinMetadata: hasKotlinMetadata)
    }

    /// Match only exact binary names and the original signature fragment.
    /// This does not look up or materialize any hierarchy entries.
    func frameworkSuperclassReference(_ name: String, child: JVMClassInfo) -> String? {
        for rule in JVMFrameworkClasspathExposureRules.superclassRewrites {
            guard name == rule.parent, child.name == rule.child,
                  child.genericSignature?.contains(rule.requiredSignatureFragment) == true
            else { continue }
            return Self.dottedTypeName(rule.parent) + "<"
                + rule.typeArguments.map(Self.dottedTypeName).joined(separator: ", ") + ">()"
        }
        return nil
    }

    /// Match a class already retrieved from the exposed view using its lookup key.
    static func matchesClasspathCapabilityClass(
        _ info: JVMClassInfo, name: String, probe: JVMClasspathCapabilityProbe
    ) -> Bool {
        guard case let .classFile(expectedName, requiresKotlinMetadata) = probe,
              name == expectedName else { return false }
        return !requiresKotlinMetadata || info.hasKotlinMetadata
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
