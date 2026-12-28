/// WorkManager marker declarations used by the existing JVM classpath route.
/// Full plugin registration and synthetic declaration dispatch are separate.
enum WorkManagerJVMCapabilities {
    static let facadeName = "androidx/work/OneTimeWorkRequestKt"
    static let builderName = "androidx/work/OneTimeWorkRequest$Builder"
    static let superclassRewrite: JVMClasspathSuperclassRewriteRule = {
        let parent = "androidx/work/WorkRequest$Builder"
        let request = "androidx/work/OneTimeWorkRequest"
        return JVMClasspathSuperclassRewriteRule(
            parent: parent, child: builderName,
            requiredSignatureFragment: "L\(parent)<L\(builderName);L\(request);>;",
            typeArguments: [builderName, request]
        )
    }()

    static let reifiedMethod = JVMClasspathCapabilityProbe.method(
        owner: facadeName,
        name: "OneTimeWorkRequestBuilder",
        descriptor: "()Landroidx/work/OneTimeWorkRequest$Builder;",
        isStatic: true
    )

    static let reifiedBuilder = JVMClasspathCapability(
        id: "androidx.work.reified-builder",
        requiredProbes: [
            .classFile(name: facadeName, requiresKotlinMetadata: true),
            reifiedMethod,
        ]
    )
}

struct WorkManagerPlugin: CompilerPlugin {
    static let syntheticFileKey = JVMPluginFileStateKey(pluginID: "androidx.work", declaration: "reified-builder")
    var id: String { Self.syntheticFileKey.pluginID }
    var jvmClasspathCapabilities: [JVMClasspathCapability] { [WorkManagerJVMCapabilities.reifiedBuilder] }
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] {
        [WorkManagerJVMCapabilities.superclassRewrite]
    }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] {
        [JVMClasspathExposureRule(methodProbe: WorkManagerJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true)]
    }
}
