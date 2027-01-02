/// Coroutine library declaration projections use actual classfile metadata,
/// not source filename authority or the Native synthetic API registry.
enum CoroutineClasspathLibrary {
    static let contextIsActive = JVMClasspathImportedPropertyProjectionRule(
        key: JVMPluginFileStateKey(pluginID: "coroutine-library", declaration: "context-is-active"),
        path: "<kswiftk-jvm-import>/coroutine-context-is-active.kt",
        source: "package kotlinx.coroutines\nval kotlin.coroutines.CoroutineContext.isActive: Boolean get() = null!!\n",
        matches: { property, getter in
            property.name == "isActive" && property.receiver == "kotlin.coroutines.CoroutineContext"
                && property.typeParameters.isEmpty && property.result == "kotlin.Boolean"
                && getter.owner.hasPrefix("kotlinx/coroutines/")
                && getter.descriptor == "(Lkotlin/coroutines/CoroutineContext;)Z"
        }
    )
}

extension JVMClasspathIndex {
    // Keep the Sema-facing query narrow; only a registered source projection
    // suppresses the Native/synthetic fallback.
    var projectsCoroutineContextIsActive: Bool {
        pluginFile(for: CoroutineClasspathLibrary.contextIsActive.key) != nil
    }
}
