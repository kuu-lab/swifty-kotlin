extension JVMForeignMethod {
    /// The physical method name is authoritative only when the classfile
    /// annotation explicitly names that same method.
    package static let jvmNameAnnotationDescriptor = "Lkotlin/jvm/JvmName;"

    package var hasExplicitJvmNameAnnotation: Bool {
        annotations.contains { annotation in
            guard annotation.descriptor == Self.jvmNameAnnotationDescriptor else { return false }
            return annotation.values.contains { key, value in
                guard key == "name", case let .constant(.string(explicit)) = value else { return false }
                return explicit == name
            }
        }
    }
}
