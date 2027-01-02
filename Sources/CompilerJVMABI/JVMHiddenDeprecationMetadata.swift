// Physical annotation carriers only; source visibility decisions stay with callers.
extension JVMAnnotation {
    package var hasHiddenDeprecationLevel: Bool {
        values.contains { name, value in
            if name == "level", case .enumEntry("Lkotlin/DeprecationLevel;", "HIDDEN") = value { return true }
            return false
        }
    }
}

extension JVMForeignMethod {
    package var isHiddenByDeprecation: Bool {
        annotations.contains { annotation in
            guard annotation.descriptor == "Lkotlin/Deprecated;" else { return false }
            return annotation.hasHiddenDeprecationLevel
        }
    }
}
