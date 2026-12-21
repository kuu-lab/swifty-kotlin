// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the explicit official Kotlin classpath contract.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-classpath

private val rowsClosedFloatingPointRangesSupportContains = mutableListOf<String>()
private fun <T> observeClosedFloatingPointRangesSupportContains(value: T) {
    val text = value.toString()
    rowsClosedFloatingPointRangesSupportContains.add(text)
    println(text)
}

private fun caseClosedFloatingPointRangesSupportContains() {
    observeClosedFloatingPointRangesSupportContains((1.0..2.0).contains(1.5))
    observeClosedFloatingPointRangesSupportContains((1.0..2.0).contains(2.5))
    observeClosedFloatingPointRangesSupportContains((1.0f..2.0f).contains(1.5f))
    observeClosedFloatingPointRangesSupportContains((1.0f..2.0f).contains(2.5f))
    observeClosedFloatingPointRangesSupportContains((2.0..1.0).isEmpty())
    observeClosedFloatingPointRangesSupportContains((2.0f..1.0f).isEmpty())
    val doubleRange = 1.0..2.0
    val floatRange = 1.0f..2.0f
    observeClosedFloatingPointRangesSupportContains(doubleRange.contains(2.0))
    observeClosedFloatingPointRangesSupportContains(floatRange.contains(2.0f))
}

private val rowsDelegatedGetOrDefaultUsesOverriddenGet = mutableListOf<String>()
private fun <T> observeDelegatedGetOrDefaultUsesOverriddenGet(value: T) {
    val text = value.toString()
    rowsDelegatedGetOrDefaultUsesOverriddenGet.add(text)
    println(text)
}

class ReadOnlyMap : Map<String, Int> by mapOf("k" to 1)
class ReadWriteMap : MutableMap<String, Int> by mutableMapOf("a" to 1)
class OverridingGet(private val backing: MutableMap<String, Int?>) : MutableMap<String, Int?> by backing {
    override fun get(key: String): Int? = if (key == "override") 20 else backing.get(key)
}

private fun caseDelegatedGetOrDefaultUsesOverriddenGet() {
    observeDelegatedGetOrDefaultUsesOverriddenGet(ReadOnlyMap()["k"])
    observeDelegatedGetOrDefaultUsesOverriddenGet(ReadWriteMap()["a"])
    val overriding = OverridingGet(mutableMapOf())
    observeDelegatedGetOrDefaultUsesOverriddenGet(overriding.get("override"))
    observeDelegatedGetOrDefaultUsesOverriddenGet(overriding.getOrDefault("override", 9))
}


private val rowsMapPropertyDelegationUsesBundledAccessors = mutableListOf<String>()
private fun <T> observeMapPropertyDelegationUsesBundledAccessors(value: T) {
    val text = value.toString()
    rowsMapPropertyDelegationUsesBundledAccessors.add(text)
    println(text)
}

private fun caseMapPropertyDelegationUsesBundledAccessors() {
    val values = mapOf("x" to 7)
    val x: Int by values
    observeMapPropertyDelegationUsesBundledAccessors(x)

    val nullableKeys = mapOf<String?, String>("name" to "Ada")
    val name: String by nullableKeys
    observeMapPropertyDelegationUsesBundledAccessors(name)

    val mutableValues = mutableMapOf("count" to 1)
    var count: Int by mutableValues
    observeMapPropertyDelegationUsesBundledAccessors(count)
    count = 2
    observeMapPropertyDelegationUsesBundledAccessors(mutableValues["count"])
}

fun main() {
    println("[closedFloatingPointRangesSupportContains]")
    rowsClosedFloatingPointRangesSupportContains.clear()
    caseClosedFloatingPointRangesSupportContains()
    check(rowsClosedFloatingPointRangesSupportContains == listOf("true", "false", "true", "false", "true", "true", "true", "true"))
    println("[delegatedGetOrDefaultUsesOverriddenGet]")
    rowsDelegatedGetOrDefaultUsesOverriddenGet.clear()
    caseDelegatedGetOrDefaultUsesOverriddenGet()
    check(rowsDelegatedGetOrDefaultUsesOverriddenGet == listOf("1", "1", "20", "20"))
    println("[mapPropertyDelegationUsesBundledAccessors]")
    rowsMapPropertyDelegationUsesBundledAccessors.clear()
    caseMapPropertyDelegationUsesBundledAccessors()
    check(rowsMapPropertyDelegationUsesBundledAccessors == listOf("7", "Ada", "1", "2"))
}
