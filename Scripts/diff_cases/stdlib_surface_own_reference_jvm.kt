// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the self-hosted JVM stdlib surface with a separate stock-runtime oracle.
// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference

private val observedStdlibOutput = mutableListOf<String>()

private fun observeStdlibOutput(value: Any?) {
    val text = value.toString()
    observedStdlibOutput.add(text)
    println(text)
}

private fun checkStdlibOutput(vararg expected: String) {
    check(observedStdlibOutput == expected.toList())
}

private fun caseBundledTriple() {
    observedStdlibOutput.clear()
    val triple = Triple(1, "a", 2.0)
    if (triple.third != 2.0) throw IllegalStateException("third")
    if (triple.toList().toString() != "[1, a, 2.0]") throw IllegalStateException("toList")
    if (triple.toString() != "(1, a, 2.0)") throw IllegalStateException("toString")
    if (triple.copy(third = 3.0).toString() != "(1, a, 3.0)") throw IllegalStateException("copy")
    observeStdlibOutput(triple)
    observeStdlibOutput(triple.third)
    observeStdlibOutput(triple.toList())
    observeStdlibOutput(Pair(1, "a").second)
    checkStdlibOutput(
        "(1, a, 2.0)", "2.0", "[1, a, 2.0]", "a"
    )
}

private fun casePutIfAbsentReflection() {
    observedStdlibOutput.clear()
    val map = linkedMapOf<String, String>()
    val reference = map::putIfAbsent
    observeStdlibOutput(reference.parameters.size)
    observeStdlibOutput(reference.callBy(mapOf(reference.parameters[0] to "key", reference.parameters[1] to "first")))
    observeStdlibOutput(reference.callBy(mapOf(reference.parameters[0] to "key", reference.parameters[1] to "replacement")))
    checkStdlibOutput(
        "2", "null", "first"
    )
}

class PutIfAbsentDelegatingMap(private val backing: MutableMap<String, String>) : MutableMap<String, String> by backing {
    override fun get(key: String): String? {
        println("get override")
        return backing.get(key)
    }
    override fun put(key: String, value: String): String? {
        println("put override")
        return backing.put(key, value)
    }
}
open class PutIfAbsentBaseMap : MutableMap<String, String> by mutableMapOf()
class PutIfAbsentChildMap : PutIfAbsentBaseMap() {
    fun addMissing() = super.putIfAbsent("super", "inserted")
}
open class PutIfAbsentQualifiedBaseMap(private val backing: MutableMap<String, String>) : MutableMap<String, String> by backing {
    override fun putIfAbsent(key: String, value: String): String? {
        println("qualified base putIfAbsent")
        return backing.putIfAbsent(key, value)
    }
}
class PutIfAbsentQualifiedChildMap : PutIfAbsentQualifiedBaseMap(mutableMapOf()), MutableMap<String, String> by mutableMapOf() {
    fun addMissing() = super<MutableMap>.putIfAbsent("qualified", "inserted")
}

private fun caseMutableMapPutIfAbsent() {
    val values = linkedMapOf<String, String?>("null" to null, "present" to "old")
    println(values.putIfAbsent("new", "first"))
    println(values.putIfAbsent("present", "replacement"))
    println(values.putIfAbsent("null", "filled"))
    println(values.entries.joinToString(",") { "${it.key}=${it.value}" })

    val typed: MutableMap<String, String?> = linkedMapOf("present" to "old")
    println(typed.putIfAbsent("present", "replacement"))
    println(typed.putIfAbsent("new", "first"))

    val delegated = PutIfAbsentDelegatingMap(mutableMapOf())
    println(delegated.putIfAbsent("key", "first"))
    println(delegated.putIfAbsent("key", "replacement"))

    println(PutIfAbsentChildMap().addMissing())
    val qualifiedChild = PutIfAbsentQualifiedChildMap()
    println(qualifiedChild.addMissing())
    println(qualifiedChild.get("qualified"))

    val referenceMap: MutableMap<String, String> = linkedMapOf()
    val reference: (String, String) -> String? = referenceMap::putIfAbsent
    println(reference("reference", "first"))
    println(reference("reference", "replacement"))
    val unitReference: (String, String) -> Unit = referenceMap::putIfAbsent
    unitReference("unit", "inserted")
    println(referenceMap.get("unit"))
}

class Checked { constructor(value: Int) { check(value == 11) } }
fun checked(value: String?): Int { check(value != null); return value.length }
fun checkedType(value: Any?): Int { check(value is String) { "type" }; return value.length }
fun recovered(value: String?): Int { val text = value ?: error("missing"); return text.length }
fun returned(): Int { check(false) { return 41 }; return 0 }
fun shorted(): Int { check(true) { return 99 }; return 7 }
fun finalized(): Int {
    try { check(false) { return 43 } }
    finally { observeStdlibOutput("finally") }
    return 0
}
class Fake {
    companion object {
        val MAX_VALUE: Int = 42
        val MIN_VALUE: Int = -7
    }
}
private fun caseOwnCollectionDestructuring() {
    val (a, b, c, d, e) = listOf(1, 2, 3, 4, 5)
    val entry = mapOf("a" to 1).entries.first()
    val (key, value) = entry
    println("$a$b$c$d$e$key$value")
}

data class Reminder(val id: String)
private fun caseOwnIterableMapToIdentity() {
    val reminders = listOf(Reminder("one"), Reminder("two"), Reminder("one"))
    val inferred = reminders.mapTo(mutableSetOf()) { it.id }
    println(inferred.joinToString())
    val destination = mutableListOf<CharSequence>("start")
    val returned = reminders.mapTo(destination) { it.id }
    println(returned === destination)
    println(returned.joinToString())
}

private fun caseOwnScalarCompanionConstants() {
    println(Int.MIN_VALUE)
    println(Int.MAX_VALUE)
    println(Long.MIN_VALUE)
    println(Long.MAX_VALUE)
    println(Byte.MIN_VALUE)
    println(Byte.MAX_VALUE)
    println(Short.MIN_VALUE)
    println(Short.MAX_VALUE)
    println(Char.MIN_VALUE.code)
    println(Char.MAX_VALUE.code)
    println(Char.MIN_HIGH_SURROGATE.code)
    println(Char.MAX_HIGH_SURROGATE.code)
    println(Char.MIN_LOW_SURROGATE.code)
    println(Char.MAX_LOW_SURROGATE.code)
    println(Char.MIN_SURROGATE.code)
    println(Char.MAX_SURROGATE.code)
    println(UInt.MIN_VALUE)
    println(UInt.MAX_VALUE)
    println(UByte.MIN_VALUE)
    println(UByte.MAX_VALUE)
    println(UShort.MIN_VALUE)
    println(UShort.MAX_VALUE)
    println(ULong.MIN_VALUE)
    println(ULong.MAX_VALUE)
    println(Int.SIZE_BITS)
    println(Int.SIZE_BYTES)
    println(Long.SIZE_BITS)
    println(Byte.SIZE_BITS)
    println(Char.SIZE_BYTES)
    println(Double.NaN)
    println(Double.POSITIVE_INFINITY)
    println(Double.NEGATIVE_INFINITY)
    println(Double.MIN_VALUE)
    println(Double.MAX_VALUE)
    println(Float.NaN)
    println(Float.POSITIVE_INFINITY)
    println(Float.NEGATIVE_INFINITY)
    println(Float.MIN_VALUE)
    println(Float.MAX_VALUE)
    println(Double.SIZE_BITS)
    println(Float.SIZE_BYTES)
    println(kotlin.Int.MAX_VALUE)
    println(Int.Companion.MIN_VALUE)
    println(java.lang.Math.PI)
    println(java.lang.Math.E)
    println(Fake.MAX_VALUE)
    println(Fake.MIN_VALUE)
}

private fun casePreconditionControlFlow() {
    observedStdlibOutput.clear()
    Checked(11)
    observeStdlibOutput(checked("abc"))
    observeStdlibOutput(checkedType("text"))
    observeStdlibOutput(recovered("ok"))
    try { recovered(null) }
    catch (failure: IllegalStateException) { observeStdlibOutput(failure.message) }
    observeStdlibOutput(returned())
    observeStdlibOutput(shorted())
    observeStdlibOutput(finalized())
    try { check(false) { return@check "local" } }
    catch (failure: IllegalStateException) { observeStdlibOutput(failure.message) }
    val failure: (Any) -> Nothing = ::error
    try { failure("reference") }
    catch (error: IllegalStateException) { observeStdlibOutput(error.message) }
    checkStdlibOutput(
        "3", "4", "2", "missing", "41", "7", "finally",
        "43", "local", "reference"
    )
}

fun main() {
    println("[bundled_triple]")
    caseBundledTriple()
    println("[put_if_absent_reflection]")
    casePutIfAbsentReflection()
    println("[mutable_map_put_if_absent]")
    caseMutableMapPutIfAbsent()
    println("[own_collection_destructuring]")
    caseOwnCollectionDestructuring()
    println("[own_iterable_map_to_identity]")
    caseOwnIterableMapToIdentity()
    println("[own_scalar_companion_constants]")
    caseOwnScalarCompanionConstants()
    println("[precondition_control_flow]")
    casePreconditionControlFlow()
}
