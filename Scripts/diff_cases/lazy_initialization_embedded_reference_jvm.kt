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

var calls = 0
val countedTop: Int by lazy { calls += 1; 10 }
class SeedBox(val seed: Int) { val value: Int by lazy { calls += 1; seed * 2 } }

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

fun caseLazyInitializationAndRetry() {
    val observed = mutableListOf<String>()
    observed.add((calls).toString())
    observed.add((countedTop).toString())
    observed.add((countedTop).toString())
    observed.add((calls).toString())
    val first = SeedBox(5)
    val second = SeedBox(7)
    observed.add((first.value).toString())
    observed.add((first.value).toString())
    observed.add((second.value).toString())
    observed.add((calls).toString())
    var attempts = 0
    val retry by lazy(LazyThreadSafetyMode.NONE) {
        attempts += 1
        if (attempts == 1) throw IllegalStateException("retry")
        42
    }
    try { observed.add((retry).toString()) } catch (e: IllegalStateException) { observed.add((e.message).toString()) }
    observed.add((retry).toString())
    observed.add((retry).toString())
    observed.add((attempts).toString())
    val nullable: String? by lazy(LazyThreadSafetyMode.PUBLICATION) {
        calls += 1
        null
    }
    observed.add((nullable).toString())
    observed.add((nullable).toString())
    observed.add((calls).toString())
    val state = lazy(lock = null) { 8 }
    observed.add((state.isInitialized()).toString())
    observed.add((state.value).toString())
    observed.add((state.isInitialized()).toString())
    check(observed == listOf(
        "0", "10", "10", "1", "10", "10", "14", "3",
        "retry", "42", "42", "2",
        "null", "null", "4", "false", "8", "true",
    ))
    for (line in observed) println(line)
}

fun main() {
    // The top-level provider publishes the property name before any reads.
    check(providerTrace == listOf("top"))
    println("[provide_delegate_returning_lazy_receives_property_token]")
    caseProvideDelegateReturningLazyReceivesPropertyToken()
    println("[lazy_initialization_and_retry]")
    caseLazyInitializationAndRetry()
}
