enum CoroutineClasspathNominalPolicy {
    /// A true Kotlin NonCancellable singleton with the exact context-element
    /// superclass uses the existing object presentation, without a companion.
    static func allowsCompanion(_ info: JVMClassInfo) -> Bool {
        !(info.name == "kotlinx/coroutines/NonCancellable" && info.isKotlinObject
            && info.superclass == "kotlin/coroutines/AbstractCoroutineContextElement")
    }
}
