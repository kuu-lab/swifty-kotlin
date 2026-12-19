import kotlin.reflect.KFunction1
import kotlin.reflect.KFunction2

private data class GenericBox<T>(val value: T)

private fun <T, R> GenericBox<T>.mapValue(transform: (T) -> R): GenericBox<R> =
    GenericBox(transform(value))

private fun selectLabel(value: Int): String = "int:$value"

private fun selectLabel(value: Any): String = "any:$value"

private fun <T : Any> choose(value: T?, fallback: () -> T): T = value ?: fallback()

private fun <T> copyValues(vararg values: T): List<T> = values.toList()

private interface InferenceNode {
    fun <T : InferenceNode> child(code: Int): T? = null
}

private class InferenceBranch : InferenceNode {
    fun parent(): InferenceNode = child(42) ?: this
    fun explicitParent(): InferenceNode = child<InferenceNode>(42) ?: this
    fun directParent(): InferenceNode? = child(42)
}

fun caseGenericOverload(): String {
    val mapped = GenericBox("kotlin").mapValue { it.length }
    val fallback = choose<String>(null) { "fallback" }
    return "${selectLabel(mapped.value)}|${selectLabel(fallback)}"
}

fun caseVarargUpcast(): String {
    val values = copyValues<Any?>(1, null, "x")
    return values.joinToString("|") { it?.toString() ?: "null" }
}

fun caseElvisGenericInference(): String {
    val branch = InferenceBranch()
    return if (branch.parent() === branch && branch.explicitParent() === branch && branch.directParent() == null) {
        "OK"
    } else {
        "fail"
    }
}

inline fun <reified T> forwardedEmpty(): Array<T> = arrayOf<T>()

inline fun <reified T> capturedEmpty(): Array<T> {
    val supplier = { forwardedEmpty<T>() }
    return supplier()
}

inline fun <reified T> T.receiverEmpty(): Array<T> = arrayOf<T>()
inline fun <reified U> typedEmpty(value: U & Any): Array<*> = value.receiverEmpty()
fun <U> erasedEmpty(value: U & Any): Array<*> = value.receiverEmpty()

fun forwardedStrings(vararg values: String): Int = values.size
fun forwardedNested(vararg values: Array<String>): Int = values.size

fun forwardingStatus(action: () -> Any?): String = try {
    action()
    "OK"
} catch (_: IllegalArgumentException) {
    "IAE"
}

fun caseReifiedComponentForwarding() {
    println("[reified_component_forwarding]")
    val strings = ::forwardedStrings
    println("captured:" + strings.callBy(mapOf(strings.parameters[0] to capturedEmpty<String>())))
    println("intersection:" + strings.callBy(mapOf(strings.parameters[0] to typedEmpty<String>("x"))))
    println("erased:" + forwardingStatus {
        strings.callBy(mapOf(strings.parameters[0] to erasedEmpty<String>("x")))
    })
    val nested = ::forwardedNested
    println("captured-nested:" + nested.callBy(mapOf(nested.parameters[0] to capturedEmpty<Array<String>>())))
}

class V {
    fun target(x: String = "x", y: String = "y", z: String = "z") = x + y + z
}

fun captureOne(f: (V, String, String) -> String): Any = f
fun captureAll(f: (V) -> String): Any = f
fun captureFull(f: (V, String, String, String) -> String): Any = f

fun caseAdaptedDefaultArgumentReferenceEquality() {
    println("[adapted_default_argument_reference_equality]")
    println(captureOne(V::target) == captureOne(V::target))
    println(captureAll(V::target) == captureAll(V::target))
    println(captureFull(V::target) == captureFull(V::target))
}

class GBox<T>(val v: T)

fun <T> gid(v: T): T = v
fun <T, U> gpair(a: T, b: U): Pair<T, U> = Pair(a, b)
fun id2(v: Int): Int = v + 1

fun caseGenericCallableReferenceMetadata() {
    println("[generic_callable_reference_metadata]")
    // KUU-3863: a generic callable reference stored as KFunctionN must keep
    // its KCallable metadata so .name resolves instead of crashing on
    // vtable/itable dispatch.
    val g: KFunction1<Int, Int> = ::gid
    println(g.name)
    println(g(5))
    val g2: KFunction1<Int, Int> = ::gid
    println(g == g2)
    val p: KFunction2<String, Int, Pair<String, Int>> = ::gpair
    println(p.name)
    println(p("a", 1).second)
    val h: KFunction1<Int, Int> = ::id2
    println(h.name)
    println(h(5))
    // Generic constructor reference: invocation must not crash either.
    val ctor: KFunction1<Int, GBox<Int>> = ::GBox
    println(ctor(7).v)
}

// Preserves source regression definitely_nonnull_type_parameter_cast.kt.
fun <T> id(value: T): T & Any = value as (T & Any)

var evaluations = 0

fun <T> produce(value: T): T {
    evaluations++
    return value
}

fun <T : CharSequence?> castWithUpperBound(value: T): T & Any = produce(value) as (T & Any)

fun case_codegen_definitely_nonnull_type_parameter_cast() {
    println(id(42))
    println(id("OK"))
    println(try { id<String?>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })

    evaluations = 0
    println(castWithUpperBound<String?>("OK"))
    println("evaluations:$evaluations")

    evaluations = 0
    println(try { castWithUpperBound<String?>(null); "NO_THROW" } catch (e: NullPointerException) { "NPE" })
    println("evaluations:$evaluations")
}

// Preserves source regression kuu_3171_nullable_generic_as_cast.kt.
// KUU-3171 / KUU-3743: check an erased result at its consuming type.
private fun <T> Any?.uncheckedCast(): T = this as T
private fun <T> foo(): T = Any() as T

private class Marker {
    override fun toString(): String = "marker"
}

fun case_codegen_kuu_3171_nullable_generic_as_cast() {
    try {
        println(Marker().uncheckedCast<Int?>())
    } catch (e: ClassCastException) {
        println("OK")
    }

    try {
        println(foo<String>().length)
    } catch (e: ClassCastException) {
        println("OK")
    }

    println(42.uncheckedCast<Int?>())
}

// Preserves source regression null_as_generic_type_parameter.kt.
// KUU-3785: a JVM checkcast never rejects null, so `null as T` to an
// unbounded type parameter returns the null sentinel instead of throwing.
// Parameters with a non-null upper bound still NPE on the erasure's
// null assertion, matching JVM.
@Suppress("UNCHECKED_CAST")
fun <T> uncheckedCastNull(): T = null as T

@Suppress("UNCHECKED_CAST")
fun <T : Any> uncheckedCastNullBounded(): T = null as T

interface Iface

@Suppress("UNCHECKED_CAST")
fun <T : Iface> uncheckedCastNullIface(): T = null as T

fun case_codegen_null_as_generic_type_parameter() {
    val a: Int? = uncheckedCastNull<Int>()
    println("int:" + if (a == null) "OK" else "FAIL:$a")
    val b: String? = uncheckedCastNull<String>()
    println("str:" + if (b == null) "OK" else "FAIL:$b")
    try {
        uncheckedCastNullBounded<Any>()
        println("bounded:no-throw")
    } catch (e: NullPointerException) {
        println("bounded:NPE")
    } catch (e: Throwable) {
        println("bounded:other")
    }
    try {
        uncheckedCastNullIface<Iface>()
        println("iface:no-throw")
    } catch (e: NullPointerException) {
        println("iface:NPE")
    } catch (e: Throwable) {
        println("iface:other")
    }
}

// KUU-3345: pass a non-reified unchecked cast through a generic function value.
private fun <T : Any> invokeIt(any: Any, extract: (T) -> String): String {
    @Suppress("UNCHECKED_CAST")
    return extract(any as T)
}

private fun caseGenericLambdaBridgeCast() {
    println("[generic_lambda_bridge_cast]")
    println(invokeIt<String>("x") { it + "OK" })
}

// KUU-3177: invoking T.() -> R after an unchecked Any as T cast must use the
// lambda's erased bridge so an incompatible receiver fails with ClassCastException.
private interface Bindings {
    val value: String
}

private class StringBindings(override val value: String) : Bindings

private fun <T : Any> invokeExtension(any: Any, extract: T.() -> String): String {
    @Suppress("UNCHECKED_CAST")
    return (any as T).extract()
}

private fun caseGenericExtensionLambdaBridgeCast() {
    println("[generic_extension_lambda_bridge_cast]")
    println(invokeExtension<Bindings>(StringBindings("OK")) { value })
    try {
        invokeExtension<Bindings>("wrong-type") { value }
        println("missing cast failure")
    } catch (_: ClassCastException) {
        println("ClassCastException")
    }
}

fun main() {
    caseGenericLambdaBridgeCast()
    caseGenericExtensionLambdaBridgeCast()
    println("[definitely_nonnull_type_parameter_cast]")
    case_codegen_definitely_nonnull_type_parameter_cast()
    println("[kuu_3171_nullable_generic_as_cast]")
    case_codegen_kuu_3171_nullable_generic_as_cast()
    println("[null_as_generic_type_parameter]")
    case_codegen_null_as_generic_type_parameter()
    println("[generic_overload] ${caseGenericOverload()}")
    println("[vararg_upcast] ${caseVarargUpcast()}")
    println("[elvis_generic_inference] ${caseElvisGenericInference()}")
    caseReifiedComponentForwarding()
    caseAdaptedDefaultArgumentReferenceEquality()
    caseGenericCallableReferenceMetadata()
}
