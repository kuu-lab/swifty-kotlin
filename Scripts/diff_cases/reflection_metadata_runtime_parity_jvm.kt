// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.reflect.KCallable
import kotlin.reflect.KClass
import kotlin.uuid.ExperimentalUuidApi

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

class Sample(val value: Int)
fun answer(): String = "answer"
fun optional(): String? = null
fun nested(): List<String?> = listOf("value", null)
fun star(): List<*> = listOf(1)
fun callback(): ((Int) -> String)? = null
fun extension(): String.(Int) -> String = { n -> this + n.toString() }
fun <T> identity(value: T): T = value
fun read(callable: KCallable<*>): String = callable.returnType.toString()
private fun caseLogicalReflectionReturnTypes() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, read(::answer)); observeDeclarationParity(results, read(Sample::value))
    observeDeclarationParity(results, read(::optional)); observeDeclarationParity(results, read(::nested)); observeDeclarationParity(results, read(::star))
    observeDeclarationParity(results, read(::callback)); observeDeclarationParity(results, read(::extension))
    val generic: (String) -> String = ::identity
    observeDeclarationParity(results, read(generic as KCallable<*>))
    observeDeclarationParity(results, Sample::class.constructors.iterator().next().returnType.toString())
    observeDeclarationParity(results, (null as KCallable<*>?)?.returnType == null)
    check(results == listOf(
        "kotlin.String", "kotlin.Int", "kotlin.String?", "kotlin.collections.List<kotlin.String?>",
        "kotlin.collections.List<*>", "((kotlin.Int) -> kotlin.String)?", "kotlin.String.(kotlin.Int) -> kotlin.String", "T",
        "Sample", "true"
    ))
}

fun callbackReceiver(): ((Int) -> String).() -> Unit = {}
fun nullableCallbackReceiver(): (((Int) -> String)?).() -> Unit = {}
fun suspendCallbackReceiver(): (suspend (Int) -> String).() -> Unit = {}
fun nullableSuspendCallbackReceiver(): ((suspend (Int) -> String)?).() -> Unit = {}
fun extensionReceiver(): (String.(Int) -> Boolean).() -> Unit = {}
fun ordinaryReceiver(): String.() -> Unit = {}
private fun caseReflectedFunctionReceivers() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, ::callbackReceiver.returnType.toString())
    observeDeclarationParity(results, ::nullableCallbackReceiver.returnType.toString())
    observeDeclarationParity(results, ::suspendCallbackReceiver.returnType.toString())
    observeDeclarationParity(results, ::nullableSuspendCallbackReceiver.returnType.toString())
    observeDeclarationParity(results, ::extensionReceiver.returnType.toString())
    observeDeclarationParity(results, ::ordinaryReceiver.returnType.toString())
    check(results == listOf(
        "(kotlin.Int) -> kotlin.String.() -> kotlin.Unit", "((kotlin.Int) -> kotlin.String)?.() -> kotlin.Unit", "suspend (kotlin.Int) -> kotlin.String.() -> kotlin.Unit", "(suspend (kotlin.Int) -> kotlin.String)?.() -> kotlin.Unit",
        "kotlin.String.(kotlin.Int) -> kotlin.Boolean.() -> kotlin.Unit", "kotlin.String.() -> kotlin.Unit"
    ))
}

private fun caseSuppressedThrowableReferences() {
    val results = mutableListOf<String>()
    val exception = RuntimeException("x")
    exception.addSuppressed(IllegalArgumentException("s"))
    val bound: () -> Array<Throwable> = exception::getSuppressed
    observeDeclarationParity(results, bound().size)
    observeDeclarationParity(results, bound()[0].message)
    val reflected = Throwable::getSuppressed
    val unbound: (Throwable) -> Array<Throwable> = reflected
    observeDeclarationParity(results, unbound(exception).size)
    observeDeclarationParity(results, unbound(exception)[0].message)
    observeDeclarationParity(results, (reflected.returnType.classifier as KClass<*>).simpleName)
    observeDeclarationParity(results, reflected.returnType.arguments.size)
    observeDeclarationParity(results, (reflected.returnType.arguments[0].type?.classifier as KClass<*>).simpleName)
    observeDeclarationParity(results, reflected.returnType.isMarkedNullable)
    check(results == listOf(
        "1", "s", "1", "s",
        "Array", "1", "Throwable", "false"
    ))
}

private fun caseExperimentalUuidAnnotation() {
    val results = mutableListOf<String>()
    val marker = ExperimentalUuidApi()
    observeDeclarationParity(results, marker is Annotation)
    check(results == listOf(
        "true"
    ))
}

private sealed class ParitySealedRoot {
    class Nested : ParitySealedRoot()
    sealed class Branch : ParitySealedRoot()
}

private class ParitySealedLeaf : ParitySealedRoot.Branch()
private sealed interface ParitySealedFamily
private object ParitySealedSingleton : ParitySealedFamily

private fun caseSealedSubclasses() {
    val direct: List<KClass<out ParitySealedRoot>> = ParitySealedRoot::class.sealedSubclasses
    val root = direct.size == 2 && direct.contains(ParitySealedRoot.Branch::class) && direct.contains(ParitySealedRoot.Nested::class)
    val branch = ParitySealedRoot.Branch::class.sealedSubclasses.single().simpleName
    val family = ParitySealedFamily::class.sealedSubclasses.single().simpleName
    println("$root/$branch/$family")
    println(Sample::class.sealedSubclasses.isEmpty())
    val nullable: KClass<*>? = null
    println(nullable?.sealedSubclasses == null)
}

fun main() {
    println("[logical_reflection_return_types]")
    caseLogicalReflectionReturnTypes()
    println("[reflected_function_receivers]")
    caseReflectedFunctionReceivers()
    println("[suppressed_throwable_references]")
    caseSuppressedThrowableReferences()
    println("[experimental_uuid_annotation]")
    caseExperimentalUuidAnnotation()
    println("[sealed_subclasses]")
    caseSealedSubclasses()
}
