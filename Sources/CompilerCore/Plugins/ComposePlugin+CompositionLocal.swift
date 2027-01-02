extension ComposePlugin {
    static let compositionLocalSourceName = "current"
    private static let compositionLocalOwner = "androidx/compose/runtime/CompositionLocal"

    static func compositionLocalProjection(in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection? {
        guard let info = classpath.classes[compositionLocalOwner] else { return nil }
        return compositionLocalProjection(info, in: classpath)
    }

    func jvmClasspathSupplementalPropertyProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection? {
        Self.compositionLocalProjection(info, in: classpath)
    }

    private static func compositionLocalProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalPropertyProjection? {
        let owner = compositionLocalOwner
        guard info.name == owner,
              let getter = classpath.composeMethod(owner: owner, name: "getCurrent",
                  descriptor: "(L\(JVMCompose.composer);I)Ljava/lang/Object;", isStatic: false),
              Self.hasJVMComposableAnnotation(getter.annotations) else { return nil }
        let name = compositionLocalSourceName
        let source: String?
        if info.kotlinMemberProperties[name] == nil, let type = info.classTypeParameterNames.first {
            let annotation = Self.jvmSourceAnnotationSuffix(composable: true,
                readOnly: Self.hasJVMReadOnlyComposableAnnotation(getter.annotations))
            source = "val \(name): `\(type)`\(annotation) get() = null!!\n"
        } else {
            // Metadata-owned properties still use the verified getter for
            // Compose lowering; only the supplemental source is suppressed.
            source = nil
        }
        return JVMClasspathSupplementalPropertyProjection(sourceName: name, source: source, getter: getter)
    }
}

// The typed classpath attachment exposes only the resolved physical getter.
// Its implementation shares the same contract as source projection.
extension JVMClasspathIndex {
    var compositionLocalGetter: JVMForeignMethod? {
        ComposePlugin.compositionLocalProjection(in: self)?.getter
    }
}
