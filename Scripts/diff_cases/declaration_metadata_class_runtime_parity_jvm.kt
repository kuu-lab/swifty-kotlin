// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.reflect.KCallable
import kotlin.reflect.KClass
import kotlin.reflect.KProperty
import kotlin.properties.Delegates
import kotlin.reflect.KMutableProperty
import kotlin.uuid.ExperimentalUuidApi
import kotlin.reflect.full.findAnnotation
import kotlin.reflect.full.memberProperties
import kotlin.reflect.full.findAnnotations
import kotlin.jvm.JvmRepeatable
import kotlin.properties.ReadWriteProperty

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

private lateinit var ownedM10PrivateTop: String
interface A { fun a(): Int }
interface B { fun b(): Int }
class OwnedM10PrivateImpl: A, B { override fun a(): Int = 1; override fun b(): Int = 2 }
fun makeA(): A { println(10); return OwnedM10PrivateImpl() }
fun makeB(): B { println(20); return OwnedM10PrivateImpl() }
class Multiple: B by makeB(), A by makeA() {
    fun ready(): Boolean = ::ownedM10PrivateTop.isInitialized
}
class Value {
    var token: KProperty<*>? = null
    operator fun provideDelegate(thisRef: Any?, p: KProperty<*>): Value { token = p; return this }
    operator fun getValue(thisRef: Any?, p: KProperty<*>): Int {
        println(p == token); println(p is KMutableProperty<*>); println(thisRef == null); return 42
    }
    operator fun setValue(thisRef: Any?, p: KProperty<*>, value: Int) { println(p == token) }
}
class OwnedM10PrivateOwner { var number: Int by Value() }
private fun caseOwnedM10PrivateFieldsDelegateOrderAndMutableTokens() {
    val multiple = Multiple(); println(multiple.a() + multiple.b()); println(multiple.ready())
    ownedM10PrivateTop = "ok"; println(multiple.ready())
    val owner = OwnedM10PrivateOwner(); println(owner.number); owner.number = 1
    var local: Int by Value(); println(local); local = 1
}

@JvmInline value class Token(val n: Int)
abstract class OwnedM11CallableBase { abstract fun echo(v: Token): Token }
class OwnedM11CallableImpl: OwnedM11CallableBase() { override fun echo(v: Token): Token = v }
class Cold { companion object { init { println("INIT") } } }
fun ownedM11TokenEcho(v: Token): Token = v
fun Token.many(p0: Int = 0, p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4, p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8, p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12, p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16, p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20, p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24, p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28, p29: Int = 29, p30: Int = 30, p31: Int = 31): Token = Token(n + p31)
@JvmName("renamed") fun named(n: Int): Int = n + 1
private fun caseOwnedM11LoweredCallableSignaturesAndClassInitialization() {
    println(Cold::class.simpleName)
    val f = ::ownedM11TokenEcho; println(f(Token(3))); println(f.call(Token(4)))
    val ctor = ::Token; println(ctor.name); println(ctor(5)); println(ctor.call(6))
    val renamed = ::named; println(renamed(8)); println(renamed.name)
    val base: OwnedM11CallableBase = OwnedM11CallableImpl(); println(base.echo(Token(7))); println(Token(1).many())
}

@Retention(AnnotationRetention.RUNTIME)
annotation class Narrow(val c: Char = '界', val b: Byte = -128, val s: Short = 32767, val chars: CharArray = ['A', '界'])
@Narrow class OwnedNarrowSample
const val LETTER: Char = '界'
private fun caseOwnedM17NarrowAnnotationConstants() {
    val a = OwnedNarrowSample::class.annotations[0] as Narrow
    println(a.c); println(a.b); println(a.s); println(a.chars[1]); println(LETTER)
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

interface Named {
    val name: String
    fun label(): String = name
}
open class OwnedM4Base(val start: Int) {
    protected fun adjusted(value: Int): Int = value + start
    open fun score(): Int = start
}
class OwnedM4Counter(var count: Int): OwnedM4Base(count), Named {
    override val name: String = "counter"
    val doubled: Int get() = count * 2
    init { count += 1 }
    constructor(): this(10) { count += 2 }
    override fun score(): Int = super.score() + count
    fun add(n: Int): Int { count += n; return count }
    fun protectedCall(): Int = adjusted(count)
    private fun secret(): Int = 3
    fun privateCall(): Int = secret()
}
fun show(x: Named): String = x.label()
private fun caseOwnedClassesConstructorsPropertiesAndDynamicDispatch() {
    val c = OwnedM4Counter()
    println(c.count)
    c.count = 20
    println(c.add(2))
    println(c.doubled)
    println(c.score())
    println(show(c))
    val b: OwnedM4Base = c
    println(b.score())
    println(c.protectedCall())
    println(c.privateCall())
}

fun trace(n: Int): Int { println(n); return n }
open class Parent(open val number: Int) {
    val copied = number
    init { println(copied) }
}
class Child(override val number: Int): Parent(number)
class Storage {
    var value = trace(1)
        get() { field += 1; return field }
        set(v) { field = v * 2 }
    init { value = 5; println(2) }
    val fixed: Int
    init { this.fixed = trace(3) }
    var raw: Int
        get() = field
    init { raw = 4 }
    constructor(n: Int) { value = n }
    constructor(): this(6) { value = 7 }
    fun readRaw(): Int = raw
}
private fun caseOwnedInitializationOrderCustomAccessorsAndConstructorChains() {
    val child = Child(7)
    println(child.number)
    println(child.copied)
    val store = Storage()
    println(store.value)
    println(store.fixed)
    println(store.readRaw())
    store.value += 1
    println(store.value)
}

open class Item { open fun number(): Int = 1 }
class ChildItem: Item() { override fun number(): Int = 2 }
interface Factory { fun create(): Item; val current: Item }
abstract class AbstractFactory: Factory {
    abstract override fun create(): ChildItem
    abstract override val current: ChildItem
}
class Maker: AbstractFactory() {
    override fun create(): ChildItem = ChildItem()
    override val current: ChildItem get() = ChildItem()
}
open class InheritedFactoryBase {
    fun create(): ChildItem = ChildItem()
    val current: ChildItem = ChildItem()
}
class InheritedMaker: InheritedFactoryBase(), Factory
interface OwnedM4A { val amount: Int get() = 3; fun score(): Int = 4 }
interface OwnedM4B: OwnedM4A
class C: OwnedM4B {
    override val amount: Int get() = super<OwnedM4B>.amount + 1
    override fun score(): Int = super<OwnedM4B>.score() + 1
}
private fun caseOwnedAbstractClassesCovariantBridgesAndInterfaceSuper() {
    val factory: Factory = Maker()
    println(factory.create().number())
    println(factory.current.number())
    val abstractFactory: AbstractFactory = Maker()
    println(abstractFactory.create().number())
    val c: OwnedM4A = C()
    println(c.amount)
    println(c.score())
    val inherited: Factory = InheritedMaker()
    println(inherited.create().number())
    println(inherited.current.number())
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
    println(Delegates.observable(1) { _, _, _ -> } is kotlin.properties.ObservableProperty<*>)
    println(Delegates.vetoable(1) { _, _, _ -> true } is kotlin.properties.ObservableProperty<*>)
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

var calls = 0
val ownedLazyTop: Int by lazy { calls += 1; 10 }
class LazyBox(val seed: Int) { val value: Int by lazy { calls += 1; seed * 2 } }
private fun caseOwnedM10LazyInitializationAndRetry() {
    println(calls); println(ownedLazyTop); println(ownedLazyTop); println(calls)
    val first = LazyBox(5); val second = LazyBox(7)
    println(first.value); println(first.value); println(second.value); println(calls)
    var attempts = 0
    val retry by lazy(LazyThreadSafetyMode.NONE) { attempts += 1; if (attempts == 1) throw IllegalStateException("retry"); 42 }
    try { println(retry) } catch (e: IllegalStateException) { println(e.message) }
    println(retry); println(retry); println(attempts)
    val nullable: String? by lazy(LazyThreadSafetyMode.PUBLICATION) { calls += 1; null }
    println(nullable); println(nullable); println(calls)
    val state = lazy(lock = null) { 8 }
    println(state.isInitialized()); println(state.value); println(state.isInitialized())
}

interface Cell<T> { var value: T; fun exchange(next: T): T; fun <R> identity(value: R): R = value }
class IntCell(override var value: Int): Cell<Int> {
    override fun exchange(next: Int): Int { val old = value; value = next; return old }
}
class Relay(delegate: Cell<Int>): Cell<Int> by delegate
class Standard: ReadWriteProperty<Any?, Int> {
    private var stored = 4
    override operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = stored
    override operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) { stored = value }
}
class ExtensionDelegate<T>(var stored: T)
operator fun <T> ExtensionDelegate<T>.getValue(thisRef: Any?, property: KProperty<*>): T = stored
operator fun <T> ExtensionDelegate<T>.setValue(thisRef: Any?, property: KProperty<*>, value: T) { stored = value }
class Holder { var member: Int by Standard() }
private fun caseOwnedM10GenericClassDelegationAndPropertyOperators() {
    val relay = Relay(IntCell(10))
    val cell: Cell<Int> = relay
    println(cell.exchange(20)); println(relay.value); relay.value = 30; println(cell.value)
    println(relay.identity("generic"))
    val h = Holder(); println(h.member); h.member = 8; println(h.member)
    var x: Int by ExtensionDelegate(3)
    x += 5; println(x)
}

interface Extensions { fun Int.doubled(): Int }
class Implementation: Extensions { override fun Int.doubled(): Int = this * 2 }
class Forward(delegate: Extensions): Extensions by delegate { fun run(): Int = 21.doubled() }
class Delegate(val value: Int)
class Owner {
    operator fun Delegate.getValue(thisRef: Owner, p: KProperty<*>): Int = value
    val number: Int by Delegate(42)
}
var computed: Int = 1
    get() = field + 1
    private set(value) { field += value }
private fun caseOwnedM10MemberExtensionDelegationAndNamedFactories() {
    println(Forward(Implementation()).run()); println(Owner().number)
    var observed: Int by Delegates.observable(onChange = { p, old, new -> println(new) }, initialValue = 1)
    observed = 2; println(observed)
    var limited: Int by Delegates.vetoable(onChange = { p, old, new -> new > old }, initialValue = 10)
    limited = 5; println(limited)
    computed = 3; println(computed)
}

var creations = 0
interface Measure { fun add(other: Meter): Meter }
@JvmInline value class Meter(val value: Int): Measure {
    init { creations += 1 }
    override fun add(other: Meter): Meter = Meter(value + other.value)
    fun step(n: Int = 1): Meter = Meter(value + n)
}
class OwnedMeterBox(val meter: Meter)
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
    println(target.add(Meter(2))); println(OwnedMeterBox(m).meter.value)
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
    println("[sealed_subclasses]")
    caseSealedSubclasses()
    println("[owned_m10_delegated_properties_and_provide_delegate]")
    caseOwnedM10DelegatedPropertiesAndProvideDelegate()
    println("[owned_m10_private_fields_delegate_order_and_mutable_tokens]")
    caseOwnedM10PrivateFieldsDelegateOrderAndMutableTokens()
    println("[owned_m11_lowered_callable_signatures_and_class_initialization]")
    caseOwnedM11LoweredCallableSignaturesAndClassInitialization()
    println("[owned_m17_narrow_annotation_constants]")
    caseOwnedM17NarrowAnnotationConstants()
    println("[owned_m11_annotation_constants_and_reflection]")
    caseOwnedM11AnnotationConstantsAndReflection()
    println("[owned_m11_property_annotations_and_varargs]")
    caseOwnedM11PropertyAnnotationsAndVarargs()
    println("[owned_m12_repeatable_annotations_and_reflection]")
    caseOwnedM12RepeatableAnnotationsAndReflection()
    println("[owned_m12_explicit_repeatable_container]")
    caseOwnedM12ExplicitRepeatableContainer()
    println("[owned_classes_constructors_properties_and_dynamic_dispatch]")
    caseOwnedClassesConstructorsPropertiesAndDynamicDispatch()
    println("[owned_initialization_order_custom_accessors_and_constructor_chains]")
    caseOwnedInitializationOrderCustomAccessorsAndConstructorChains()
    println("[owned_abstract_classes_covariant_bridges_and_interface_super]")
    caseOwnedAbstractClassesCovariantBridgesAndInterfaceSuper()
    println("[owned_m10_class_delegation_and_overrides]")
    caseOwnedM10ClassDelegationAndOverrides()
    println("[owned_m10_standard_delegates_and_initialization_order]")
    caseOwnedM10StandardDelegatesAndInitializationOrder()
    println("[owned_m10_delegated_invoke_and_lazy_interface_bridges]")
    caseOwnedM10DelegatedInvokeAndLazyInterfaceBridges()
    println("[owned_m10_lazy_initialization_and_retry]")
    caseOwnedM10LazyInitializationAndRetry()
    println("[owned_m10_generic_class_delegation_and_property_operators]")
    caseOwnedM10GenericClassDelegationAndPropertyOperators()
    println("[owned_m10_member_extension_delegation_and_named_factories]")
    caseOwnedM10MemberExtensionDelegationAndNamedFactories()
    println("[owned_m11_value_classes_boxing_dispatch_and_defaults]")
    caseOwnedM11ValueClassesBoxingDispatchAndDefaults()
    println("[owned_m11_reference_and_wide_value_classes]")
    caseOwnedM11ReferenceAndWideValueClasses()
    println("[owned_m13_array_value_classes]")
    caseOwnedM13ArrayValueClasses()
}
