// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.reflect.KCallable
import kotlin.reflect.KClass
import kotlin.reflect.KProperty
import kotlin.properties.Delegates
import kotlin.uuid.ExperimentalUuidApi
import kotlin.reflect.full.findAnnotation
import kotlin.reflect.full.memberProperties
import kotlin.reflect.full.findAnnotations
import kotlin.jvm.JvmRepeatable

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
    println(apply(4) { "item=$it" })
    println(add { left, right -> left + right })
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
    println(Schedule.empty().count)
    println(Room.create().number())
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

class OwnedDelegateValue(private var stored: Int) {
    operator fun getValue(owner: Any?, property: KProperty<*>): Int { println(property.name); return stored }
    operator fun setValue(owner: Any?, property: KProperty<*>, value: Int) { println(property.name); stored = value }
}
class OwnedDelegateProvider {
    operator fun provideDelegate(owner: Any?, property: KProperty<*>): OwnedDelegateValue { println(property.name); return OwnedDelegateValue(10) }
}
var top: Int by OwnedDelegateValue(1)
class OwnedDelegateBox { var number: Int by OwnedDelegateProvider() }
private fun caseOwnedM10DelegatedPropertiesAndProvideDelegate() {
    println(top); top = 2; println(top)
    val box = OwnedDelegateBox(); println(box.number); box.number += 5; println(box.number)
    var local: Int by OwnedDelegateValue(3)
    val change = { local += 4; local }
    println(change()); println(change())
}

@Retention(AnnotationRetention.RUNTIME)
@Target(AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.VALUE_PARAMETER)
annotation class OwnedReflectionLabel(val text: String, val count: Int = 2 * 3)
enum class Kind { ONE, TWO }
annotation class Details(val label: OwnedReflectionLabel, val kind: Kind, val numbers: IntArray, val type: KClass<*>, val types: Array<KClass<*>>)
@OwnedReflectionLabel("box", 42)
@Details(OwnedReflectionLabel("nested"), Kind.TWO, [1, 2, 3], Box::class, [Int::class, Box::class])
class Box(@field:OwnedReflectionLabel("field") @get:OwnedReflectionLabel("getter") var value: Int)
@OwnedReflectionLabel("function") fun tagged(@OwnedReflectionLabel("parameter") n: Int): Int = n
private fun caseOwnedM11AnnotationConstantsAndReflection() {
    println(Box::class.annotations.size)
    val label = Box::class.findAnnotation<OwnedReflectionLabel>()!!
    println(label.text); println(label.count)
    val details = Box::class.findAnnotation<Details>()!!
    println(details.label.text); println(details.kind); println(details.numbers[1]); println(details.type.simpleName); println(details.types[0].simpleName)
    println(Box::class.memberProperties.size)
    println(::tagged.annotations.size)
    println(Box::class.java.getAnnotation(OwnedReflectionLabel::class.java)!!.text)
}

@Target(AnnotationTarget.PROPERTY) annotation class PropertyTag(val name: String)
annotation class Tags(vararg val names: String = ["default"])
@Tags class DefaultMarked
object Constants { init { println("UNEXPECTED INIT") }; const val NUMBER = 42 }
@PropertyTag("top") val ownedPropertyAnnotationTop = 1
class OwnedPropertyAnnotationBox { @PropertyTag("member") var value = 2 }
@Tags(names = ["one", "two"]) class Marked
private fun caseOwnedM11PropertyAnnotationsAndVarargs() {
    println(::ownedPropertyAnnotationTop.findAnnotation<PropertyTag>()!!.name)
    println(OwnedPropertyAnnotationBox::value.findAnnotation<PropertyTag>()!!.name)
    val tags = Marked::class.findAnnotation<Tags>()!!
    println(tags.names.size); println(tags.names[0]); println(tags.names[1])
    println(DefaultMarked::class.findAnnotation<Tags>()!!.names[0]); println(Constants.NUMBER)
}

@Repeatable annotation class Tag(val value: String)
@Tag("one") @Tag("two") class OwnedRepeatableMarked {
    @get:Tag("get1") @get:Tag("get2") var value = 1
}
@Tag("fun1") @Tag("fun2") fun ownedRepeatableTagged(@Tag("p1") @Tag("p2") value: Int): Int = value
@Target(AnnotationTarget.PROPERTY) @Repeatable annotation class OwnedRepeatablePropertyTag(val value: Int)
@OwnedRepeatablePropertyTag(3) @OwnedRepeatablePropertyTag(4) val ownedRepeatableTop = 1
@Tag("single") class Single
private fun caseOwnedM12RepeatableAnnotationsAndReflection() {
    val tags = OwnedRepeatableMarked::class.findAnnotations<Tag>()
    println(tags.size); println(tags[0].value); println(tags[1].value)
    println(OwnedRepeatableMarked::class.annotations.size)
    println(OwnedRepeatableMarked::class.java.getAnnotationsByType(Tag::class.java).size)
    val f = ::ownedRepeatableTagged; println(f.findAnnotations<Tag>()[1].value)
    println(f.parameters[0].findAnnotations<Tag>()[0].value)
    println(::ownedRepeatableTop.findAnnotations<OwnedRepeatablePropertyTag>()[1].value)
    println(Single::class.findAnnotations<Tag>()[0].value)
}

@Target(AnnotationTarget.CLASS) annotation class OwnedExplicitTags(val value: Array<OwnedExplicitTag>, val note: String = "custom")
@Target(AnnotationTarget.CLASS) @Repeatable @JvmRepeatable(OwnedExplicitTags::class) annotation class OwnedExplicitTag(val value: Int)
@OwnedExplicitTag(1) @OwnedExplicitTag(2) class OwnedExplicitMarked
@Target(AnnotationTarget.ANNOTATION_CLASS) annotation class MetaTags(val value: Array<MetaTag>)
@Target(AnnotationTarget.CLASS) @JvmRepeatable(MetaTags::class) annotation class MetaTag
@MetaTag @MetaTag annotation class MetaMarked
private fun caseOwnedM12ExplicitRepeatableContainer() {
    val tags = OwnedExplicitMarked::class.findAnnotations<OwnedExplicitTag>()
    println(tags.size); println(tags[0].value); println(tags[1].value)
    val javaTags = OwnedExplicitMarked::class.java.getAnnotationsByType(OwnedExplicitTag::class.java)
    println(javaTags.size); println(javaTags[1].value)
}

interface Counter { var value: Int; fun next(step: Int = 1): Int; fun twice(): Int = next(2) }
class Store(override var value: Int): Counter { override fun next(step: Int): Int { value += step; return value } }
class OwnedM10CounterForward(var target: Counter): Counter by target
class Override(target: Counter): Counter by target { override fun next(step: Int): Int = step * 10 }
object Global: Counter by Store(20)
class AnonymousDelegate: Counter by (object: Counter by Store(50) {}) { fun read(): Int = value }
private fun caseOwnedM10ClassDelegationAndOverrides() {
    val store = Store(10)
    val forward = OwnedM10CounterForward(store)
    println(forward.next()); forward.value = 30; println(store.value)
    forward.target = Store(100)
    println(forward.twice()); println(forward.value)
    val override = Override(store)
    println(override.next(3)); println(override.twice())
    println(Global.next())
    val anonymous: Counter = object: Counter by Store(40) {}
    println(anonymous.next())
    val captured: Counter = object: Counter by store {}
    println(captured.next()); println(AnonymousDelegate().read())
}

fun mark(n: Int): Int { println(n); return n }
interface I { fun read(): Int }
class Impl(val n: Int): I { override fun read(): Int = n }
open class Base { init { println(1) } }
class Wrapper: Base(), I by Impl(mark(2)) {
    val value: Int by lazy { mark(5) }
    val initial = mark(3)
    init { println(4) }
}
private fun caseOwnedM10StandardDelegatesAndInitializationOrder() {
    val wrapper = Wrapper(); println(wrapper.read()); println(wrapper.value); println(wrapper.value)
    var observed: Int by Delegates.observable(1) { p, old, new -> println(p.name); println(old); println(new) }
    observed = 2; println(observed)
    var accepted: Int by Delegates.vetoable(10) { p, old, new -> new > old }
    accepted = 5; println(accepted); accepted = 20; println(accepted)
    var required: String by Delegates.notNull()
    try { println(required) } catch (e: IllegalStateException) { println("missing") }
    required = "ready"; println(required)
}

interface Operation { operator fun invoke(n: Int = 21): Int }
class OwnedM10OperationImplementation: Operation { override fun invoke(n: Int): Int = n * 2 }
class OwnedM10OperationForward(delegate: Operation): Operation by delegate
class Immediate: Lazy<Int> {
    override val value: Int get() = 42
    override fun isInitialized(): Boolean = true
}
class LazyForward(delegate: Lazy<Int>): Lazy<Int> by delegate
private fun caseOwnedM10DelegatedInvokeAndLazyInterfaceBridges() {
    val operation = OwnedM10OperationForward(OwnedM10OperationImplementation())
    println(operation()); println(OwnedM10OperationForward(OwnedM10OperationImplementation())(20))
    val direct: Lazy<Int> = Immediate()
    println(direct.value)
    val forwarded: Lazy<Int> = LazyForward(direct)
    println(forwarded.value); println(forwarded.isInitialized())
    val delegated: Int by Immediate(); println(delegated)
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
    println("[sealed_subclasses]")
    caseSealedSubclasses()
    println("[owned_m10_delegated_properties_and_provide_delegate]")
    caseOwnedM10DelegatedPropertiesAndProvideDelegate()
    println("[owned_m11_annotation_constants_and_reflection]")
    caseOwnedM11AnnotationConstantsAndReflection()
    println("[owned_m11_property_annotations_and_varargs]")
    caseOwnedM11PropertyAnnotationsAndVarargs()
    println("[owned_m12_repeatable_annotations_and_reflection]")
    caseOwnedM12RepeatableAnnotationsAndReflection()
    println("[owned_m12_explicit_repeatable_container]")
    caseOwnedM12ExplicitRepeatableContainer()
    println("[owned_m10_class_delegation_and_overrides]")
    caseOwnedM10ClassDelegationAndOverrides()
    println("[owned_m10_standard_delegates_and_initialization_order]")
    caseOwnedM10StandardDelegatesAndInitializationOrder()
    println("[owned_m10_delegated_invoke_and_lazy_interface_bridges]")
    caseOwnedM10DelegatedInvokeAndLazyInterfaceBridges()
}
