/// WorkManager marker declarations used by the existing JVM classpath route.
/// Full plugin registration and synthetic declaration dispatch are separate.
enum WorkManagerJVMCapabilities {
    static let facadeName = "androidx/work/OneTimeWorkRequestKt"
    static let builderName = "androidx/work/OneTimeWorkRequest$Builder"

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
    let id = "androidx.work"
    var jvmClasspathCapabilities: [JVMClasspathCapability] { [WorkManagerJVMCapabilities.reifiedBuilder] }
    var jvmClasspathExposureRules: [JVMClasspathExposureRule] {
        [JVMClasspathExposureRule(methodProbe: WorkManagerJVMCapabilities.reifiedMethod, requiresKotlinMetadata: true)]
    }
}
