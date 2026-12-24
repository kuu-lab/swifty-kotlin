// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// Keep the name-sensitive eager top delegate isolated from other suites.

import kotlin.reflect.KProperty

private val providerTrace = mutableListOf<String>()

class Provider {
    operator fun provideDelegate(thisRef: Any?, property: KProperty<*>): Lazy<Int> {
        providerTrace.add(property.name)
        return lazy {
            providerTrace.add("initialize")
            42
        }
    }
}
val top: Int by Provider()
class Box { val number: Int by Provider() }

fun caseProvideDelegateReturningLazyReceivesPropertyToken() {
    providerTrace.add((top).toString())
    providerTrace.add((top).toString())
    val box = Box()
    providerTrace.add((box.number).toString())
    providerTrace.add((box.number).toString())
    val local: Int by Provider()
    providerTrace.add((local).toString())
    providerTrace.add((local).toString())
    check(providerTrace == listOf(
        "top", "initialize", "42", "42",
        "number", "initialize", "42", "42",
        "local", "initialize", "42", "42",
    ))
    for (line in providerTrace) println(line)
}

fun main() {
    // The top-level provider publishes the property name before any reads.
    check(providerTrace == listOf("top"))
    println("[provide_delegate_returning_lazy_receives_property_token]")
    caseProvideDelegateReturningLazyReceivesPropertyToken()
}
