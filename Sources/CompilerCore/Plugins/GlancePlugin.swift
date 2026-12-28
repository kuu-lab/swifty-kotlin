/// Glance marker declarations used by the existing JVM classpath route.
/// The complete ordinary/default target selection still belongs to Lean.
enum GlanceJVMCapabilities {
    static let facadeName = "androidx/glance/action/StartActivityActionKt"

    static let reifiedMethod = JVMClasspathCapabilityProbe.method(
        owner: facadeName,
        name: "actionStartActivity",
        descriptor: "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;",
        isStatic: true
    )

    // Do not preflight the reified method: the old route always invokes the
    // target scan after this metadata gate, including incomplete candidates.
    static let facade = JVMClasspathCapability(
        id: "androidx.glance.activity-action",
        requiredProbes: [.classFile(name: facadeName, requiresKotlinMetadata: true)]
    )
}

struct GlancePlugin: CompilerPlugin {
    static let syntheticFileKey = JVMPluginFileStateKey(pluginID: "androidx.glance", declaration: "activity-action")
    var id: String { Self.syntheticFileKey.pluginID }
    var jvmClasspathCapabilities: [JVMClasspathCapability] { [GlanceJVMCapabilities.facade] }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] {
        [JVMClasspathExposureRule(methodProbe: GlanceJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true)]
    }
}
