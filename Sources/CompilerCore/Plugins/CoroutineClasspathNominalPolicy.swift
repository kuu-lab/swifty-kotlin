/// The frontend's CoroutineDispatcher declaration owns its generic
/// CoroutineContext hierarchy. Importing an erased classfile nominal would
/// replace that declaration and lose key/supertype information.
enum CoroutineClasspathNominalPolicy {
    static let coveredNominals: Set<String> = ["kotlinx/coroutines/CoroutineDispatcher"]

    /// A true Kotlin NonCancellable singleton with the exact context-element
    /// superclass uses the existing object presentation, without a companion.
    static func allowsCompanion(_ info: JVMClassInfo) -> Bool {
        !(info.name == "kotlinx/coroutines/NonCancellable" && info.isKotlinObject
            && info.superclass == "kotlin/coroutines/AbstractCoroutineContextElement")
    }
}
