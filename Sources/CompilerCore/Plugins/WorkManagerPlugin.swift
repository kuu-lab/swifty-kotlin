/// WorkManager marker declarations used by the existing JVM classpath route.
/// Full dynamic plugin registration remains separate.
enum WorkManagerJVMCapabilities {
    static let facadeName = "androidx/work/OneTimeWorkRequestKt"
    static let builderName = "androidx/work/OneTimeWorkRequest$Builder"
    private static let workRequestBuilder = "androidx/work/WorkRequest$Builder"
    static let ownerResult = JVMClasspathOwnerResultRule(owner: workRequestBuilder, resultTypeParameters: ["B", "W"])
    static let superclassRewrite: JVMClasspathSuperclassRewriteRule = {
        let parent = workRequestBuilder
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
    var jvmClasspathOwnerResultRules: [JVMClasspathOwnerResultRule] { [WorkManagerJVMCapabilities.ownerResult] }
    var jvmClasspathSuperclassRewriteRules: [JVMClasspathSuperclassRewriteRule] {
        [WorkManagerJVMCapabilities.superclassRewrite]
    }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] {
        [JVMClasspathExposureRule(methodProbe: WorkManagerJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true)]
    }

    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        guard context.classpath.oneTimeWorkRequestConstructor != nil else { return }
        let source = """
        package androidx.work
        inline fun <reified W : androidx.work.ListenableWorker> OneTimeWorkRequestBuilder(): androidx.work.OneTimeWorkRequest.Builder = null!!
        """
        context.register(source, path: "<kswiftk-jvm-import>/workmanager-builder.kt", key: Self.syntheticFileKey)
    }

    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try context.builder.importedOneTimeWorkRequestBuilder(context.binding, id: context.expression)
    }
}
