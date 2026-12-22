// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.reflect.KCallable
import kotlin.reflect.KClass
import kotlin.uuid.ExperimentalUuidApi

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

@Target(AnnotationTarget.TYPE)
annotation class Marker(val id: Int = 0)

fun <T> apply(value: T, transform: @Marker (item: T) -> String): String =
    transform(value)

fun add(transform: @Marker(2) (left: Int, right: Int) -> Int): Int =
    transform(2, 3)

private fun caseAnnotatedFunctionParameters() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, apply(4) { "item=$it" })
    observeDeclarationParity(results, add { left, right -> left + right })
    check(results == listOf(
        "item=4", "5"
    ))
}

annotation class Label(val text: String = "default", val count: Int = 3)
annotation class Values(val values: IntArray)
var events: String = ""
fun text(): String { events += "text;"; return "named" }
fun count(): Int { events += "count;"; return 7 }
@OptIn(ExperimentalTypeInference::class)
private fun caseAnnotationConstructors() {
    val results = mutableListOf<String>()
    val marker = OverloadResolutionByLambdaReturnType()
    observeDeclarationParity(results, marker is OverloadResolutionByLambdaReturnType)
    observeDeclarationParity(results, marker == OverloadResolutionByLambdaReturnType())
    val defaults = Label()
    observeDeclarationParity(results, defaults.text); observeDeclarationParity(results, defaults.count)
    val named = Label(count = count(), text = text())
    observeDeclarationParity(results, events); observeDeclarationParity(results, named.text); observeDeclarationParity(results, named.count)
    observeDeclarationParity(results, defaults == Label("default", 3))
    val array = Values(intArrayOf(1, 2))
    observeDeclarationParity(results, array.values[1]); observeDeclarationParity(results, array == Values(intArrayOf(1, 2)))
    check(results == listOf(
        "true", "true", "default", "3",
        "count;text;", "named", "7", "true",
        "2", "true"
    ))
}

annotation class Classes(val types: Array<KClass<*>> = [Int::class], val scalar: KClass<*> = String::class, val names: Array<String> = ["default"])
private fun caseAnnotationClassArrays() {
    val results = mutableListOf<String>()
    val explicit = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
    observeDeclarationParity(results, explicit.types[0].simpleName); observeDeclarationParity(results, explicit.types[1].simpleName)
    observeDeclarationParity(results, explicit.scalar.simpleName)
    observeDeclarationParity(results, Classes(emptyArray<KClass<*>>()).types.size)
    val defaults = Classes()
    observeDeclarationParity(results, defaults.types[0].simpleName); observeDeclarationParity(results, defaults.scalar.simpleName)
    observeDeclarationParity(results, defaults.names[0]); observeDeclarationParity(results, explicit.names[1])
    val copy = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
    observeDeclarationParity(results, explicit == copy); observeDeclarationParity(results, (explicit as Any).hashCode() == (copy as Any).hashCode())
    check(results == listOf(
        "String", "Int", "Int", "0",
        "Int", "String", "default", "right",
        "true", "true"
    ))
}

data class Schedule(val count: Int) {
    companion object
}

class Room {
    companion object Factory
    fun number(): Int = 42
}

fun Schedule.Companion.empty(): Schedule = Schedule(0)
fun Room.Factory.create(): Room = Room()

private fun caseBodylessCompanions() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, Schedule.empty().count)
    observeDeclarationParity(results, Room.create().number())
    check(results == listOf(
        "0", "42"
    ))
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

var creations = 0
interface Measure { fun add(other: Meter): Meter }
@JvmInline value class Meter(val value: Int): Measure {
    init { creations += 1 }
    override fun add(other: Meter): Meter = Meter(value + other.value)
    fun step(n: Int = 1): Meter = Meter(value + n)
}
class Box(val meter: Meter)
fun twice(m: Meter = Meter(5)): Meter = Meter(m.value * 2)
fun meterIdentity(m: Meter?): Meter? = m
fun <T> same(value: T): T = value
private fun caseOwnedM11ValueClassesBoxingDispatchAndDefaults() {
    val m = Meter(20)
    val boxed: Any = m
    println(creations); println(boxed); println(creations)
    val list = listOf(m); println(list[0].value); println(same(m).value)
    println(twice(m)); println(twice()); println(m.step()); println(m.step(3))
    val target: Measure = m
    println(target.add(Meter(2))); println(Box(m).meter.value)
    println(meterIdentity(null)); println(meterIdentity(m)); println(m == Meter(20)); println(m.hashCode())
    val capture = { m.value }; println(capture())
    val holder = object { fun read(): Int = m.value }; println(holder.read())
}

@JvmInline value class Text(val value: String)
@JvmInline value class OptionalText(val value: String?)
@JvmInline value class Wide(val value: Long)
@JvmInline value class Real(val value: Double)
fun text(v: Text?): Text? = v
fun optionalText(v: OptionalText?): OptionalText? = v
fun wide(v: Wide): Wide = Wide(v.value + 1L)
fun real(v: Real): Real = v
private fun caseOwnedM11ReferenceAndWideValueClasses() {
    println(text(null)); println(text(Text("hello")))
    println(optionalText(null)); println(optionalText(OptionalText(null)))
    println(wide(Wide(9000000000L))); println(real(Real(2.5)))
    val nan = Real(0.0 / 0.0)
    println(nan == Real(0.0 / 0.0)); println(Real(0.0) == Real(-0.0))
    println(Text::class.isValue); println(Wide::class.simpleName)
}

@JvmInline value class Numbers(val value: IntArray)
@JvmInline value class Optional(val value: IntArray?)
@JvmInline value class Items<T>(val value: Array<T>)
fun echo(v: Numbers): Numbers = v
fun optionalNumbers(v: Numbers?): Numbers? = v
private fun caseOwnedM13ArrayValueClasses() {
    val raw = intArrayOf(1, 2)
    val first = Numbers(raw); val second = Numbers(raw)
    println(echo(first)); println(first == second); println(first == Numbers(intArrayOf(1, 2)))
    println(first.hashCode()); println(optionalNumbers(null)); println(optionalNumbers(first))
    raw[0] = 3; println(first); println(first.hashCode())
    val none = Optional(null); println(none); println(none.hashCode()); println(none == Optional(null))
    val items = Items(arrayOf("a", "b")); val values: Array<String> = items.value
    println(items); println(values[1]); println(items.hashCode())
    val read = { first.value[0] }; println(read())
}

fun main() {
    println("[annotated_function_parameters]")
    caseAnnotatedFunctionParameters()
    println("[annotation_constructors]")
    caseAnnotationConstructors()
    println("[annotation_class_arrays]")
    caseAnnotationClassArrays()
    println("[bodyless_companions]")
    caseBodylessCompanions()
    println("[logical_reflection_return_types]")
    caseLogicalReflectionReturnTypes()
    println("[reflected_function_receivers]")
    caseReflectedFunctionReceivers()
    println("[suppressed_throwable_references]")
    caseSuppressedThrowableReferences()
    println("[experimental_uuid_annotation]")
    caseExperimentalUuidAnnotation()
    println("[owned_m11_value_classes_boxing_dispatch_and_defaults]")
    caseOwnedM11ValueClassesBoxingDispatchAndDefaults()
    println("[owned_m11_reference_and_wide_value_classes]")
    caseOwnedM11ReferenceAndWideValueClasses()
    println("[owned_m13_array_value_classes]")
    caseOwnedM13ArrayValueClasses()
}
