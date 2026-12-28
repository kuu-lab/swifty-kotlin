// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.coroutines.*
import kotlin.reflect.KFunction
import kotlin.reflect.KParameter

private val officialGenericsResults = mutableListOf<String>()

private fun <T> observeGenericsOfficial(actual: T) {
    val text = actual.toString()
    officialGenericsResults.add(text)
    println(text)
}

inline fun <reified T> predicate(): (Any?) -> Boolean = { it is T }
inline fun <reified T> caster(): (Any?) -> T? = { it as? T }
inline fun <reified T: Any> token(): () -> String = { T::class.java.name }
inline fun <reified T> factory(): (Int) -> Array<T?> = { arrayOfNulls<T>(it) }
inline fun <reified T> unsafe(): (Any?) -> T = { it as T }
inline fun <reified T: Number> m15BoundedArray(n: Int): Array<T?> = arrayOfNulls<T>(n)
inline fun <reified T> m15NestedPredicate(): () -> ((Any?) -> Boolean) = { predicate<T>() }
inline fun <reified T> arrays(): (Any?) -> Boolean = predicate<Array<T>>()
private fun caseM15EscapingReifiedClosures() {
    val p = predicate<Int>(); observeGenericsOfficial(p(1)); observeGenericsOfficial(p("wrong")); observeGenericsOfficial(p(null))
    val nullable = predicate<String?>(); observeGenericsOfficial(nullable(null)); observeGenericsOfficial(nullable("yes")); observeGenericsOfficial(nullable(1))
    val c = caster<Int>(); observeGenericsOfficial(c(7)); observeGenericsOfficial(c("wrong"))
    observeGenericsOfficial(token<Int>()()); observeGenericsOfficial(factory<String>()(2).javaClass.name)
    try { unsafe<String>()(null) } catch (e: NullPointerException) { observeGenericsOfficial("null cast") }
    try { unsafe<String>()(1) } catch (e: ClassCastException) { observeGenericsOfficial("bad cast") }
    observeGenericsOfficial(m15BoundedArray<Int>(1).javaClass.name)
    observeGenericsOfficial(m15NestedPredicate<String>()()("yes")); observeGenericsOfficial(arrays<Int>()(arrayOf(1))); observeGenericsOfficial(arrays<Int>()(arrayOf("wrong")))
}

var castRouteEvaluations = 0
fun castRouteText(): Any? { castRouteEvaluations += 1; return "text" }
fun castRouteNothing(): Any? { castRouteEvaluations += 1; return null }
private fun caseTypeCheckAndCastRoutesEvaluateTheirSourceOnce() {
    observeGenericsOfficial(castRouteText() as String)
    observeGenericsOfficial(castRouteEvaluations)
    observeGenericsOfficial(castRouteText() as? Int == null)
    observeGenericsOfficial(castRouteEvaluations)
    observeGenericsOfficial(castRouteText() is String)
    observeGenericsOfficial(castRouteEvaluations)
    try {
        castRouteNothing() as String
        observeGenericsOfficial("missing null cast")
    } catch (e: NullPointerException) {
        observeGenericsOfficial(e.message)
    }
    observeGenericsOfficial(castRouteEvaluations)
    observeGenericsOfficial(castRouteNothing() as? String == null)
    observeGenericsOfficial(castRouteEvaluations)
    observeGenericsOfficial(castRouteNothing() is String?)
    observeGenericsOfficial(castRouteEvaluations)
    observeGenericsOfficial(castRouteNothing() as? MutableList<String> == null)
    observeGenericsOfficial(castRouteEvaluations)
}

class Base(val offset: Int)

context(base: Base)
fun Int.counter(): (Int) -> Int {
    var total = 0
    fun add(delta: Int): Int {
        total += delta
        return base.offset + this@counter + total
    }
    observeGenericsOfficial(add(1))
    return ::add
}

private fun caseLocalFunctionCapturesKeepReceiversAndSharedCell() {
    val count = with(Base(10)) { 20.counter() }
    observeGenericsOfficial(count(2))
    observeGenericsOfficial(count(3))
}

private fun caseLocalNominalCapturesShareMutableDirectAndUnitStorage() {
    var mutable = 1
    val direct = 4
    val unitValue = Unit

    class Local {
        fun update() {
            mutable += 2
        }
        fun read(): String {
            val unitIsSame = unitValue === Unit
            return "$mutable|$direct|$unitIsSame"
        }
    }
    val local = Local()
    local.update()
    observeGenericsOfficial(local.read())
    observeGenericsOfficial(mutable)
}

@JvmInline value class V(val value: Int)
inline fun <reified T> test(value: Any?): Boolean = value is T
inline fun <reified T> cast(value: Any?): T = value as T
inline fun <reified T> safe(value: Any?): T? = value as? T
inline fun <reified T: Any> klass(): kotlin.reflect.KClass<T> = T::class
inline fun <reified T> array(n: Int): Array<T?> = arrayOfNulls<T>(n)
inline fun <reified U> forward(value: Any?): Boolean = test<U>(value)
inline fun <reified U> arrayTest(value: Any?): Boolean = test<Array<U>>(value)
inline fun <reified T: Number> bounded(value: Any?): T = value as T
private fun caseM15ReifiedOperationsAndForwarding() {
    observeGenericsOfficial(test<Int>(21)); observeGenericsOfficial(test<String>(21)); observeGenericsOfficial(test<Int?>(null)); observeGenericsOfficial(test<Int>(null))
    observeGenericsOfficial(cast<Int>(21)); observeGenericsOfficial(safe<Int>("wrong")); observeGenericsOfficial(safe<String>("text"))
    observeGenericsOfficial(klass<Int>().simpleName); observeGenericsOfficial(klass<Int>().java.name); observeGenericsOfficial(klass<String>().java.name)
    val a = array<String>(2); a[1] = "item"; observeGenericsOfficial(a.size); observeGenericsOfficial(a[1]); observeGenericsOfficial(a.javaClass.name)
    observeGenericsOfficial(array<Int>(1).javaClass.name); observeGenericsOfficial(forward<String>("yes"))
    observeGenericsOfficial(arrayTest<String>(arrayOf("yes"))); observeGenericsOfficial(arrayTest<String>(arrayOf(1)))
    observeGenericsOfficial(test<V>(V(7))); observeGenericsOfficial(cast<V>(V(8))); observeGenericsOfficial(bounded<Int>(9))
    try { cast<String>(21) } catch (e: ClassCastException) { observeGenericsOfficial("cast") }
}

interface Probe {
    val initial: Boolean
    val name: String
    fun matches(v: Any?): Boolean
    fun cast(v: Any?): Any?
    fun safe(v: Any?): Any?
    fun array(n: Int): Array<out Any?>
    fun nested(): (Any?) -> Boolean
}
inline fun <reified T> probe(seed: Any?): Probe = object: Probe {
    override val initial = seed is T
    override val name: String get() = T::class.java.name
    override fun matches(v: Any?): Boolean = v is T
    override fun cast(v: Any?): Any? = v as T
    override fun safe(v: Any?): Any? = v as? T
    override fun array(n: Int): Array<out Any?> = arrayOfNulls<T>(n)
    override fun nested(): (Any?) -> Boolean = { it is T }
}
interface ReifiedBox<T> { fun get(): T; fun matches(v: Any?): Boolean }
inline fun <reified T> box(value: T): ReifiedBox<T> = object: ReifiedBox<T> {
    override fun get(): T = value
    override fun matches(v: Any?): Boolean = v is T
}
private fun caseM16AnonymousObjectsCaptureRuntimeTypes() {
    val a = probe<Int>(1); val b = probe<String?>(null)
    observeGenericsOfficial(a.javaClass == probe<Int>(2).javaClass)
    observeGenericsOfficial(a.initial); observeGenericsOfficial(b.initial); observeGenericsOfficial(a.name); observeGenericsOfficial(b.name)
    observeGenericsOfficial(a.matches(2)); observeGenericsOfficial(a.matches("wrong")); observeGenericsOfficial(a.matches(null)); observeGenericsOfficial(b.matches(null))
    observeGenericsOfficial(a.cast(7)); observeGenericsOfficial(a.safe("wrong")); observeGenericsOfficial(b.cast(null))
    observeGenericsOfficial(a.array(2).javaClass.name); observeGenericsOfficial(b.array(1).javaClass.name)
    observeGenericsOfficial(a.nested()(1)); observeGenericsOfficial(b.nested()(null))
    try { a.cast(null) } catch (e: NullPointerException) { observeGenericsOfficial("null") }
    try { a.cast("wrong") } catch (e: ClassCastException) { observeGenericsOfficial("cast") }
    val x = box(9); val y = box("text"); observeGenericsOfficial(x.get()); observeGenericsOfficial(y.get()); observeGenericsOfficial(x.matches("wrong")); observeGenericsOfficial(y.matches("yes"))
}

val Int.dbl: Int get() = this * 2
val String.lastC: Char get() = this[length - 1]
var StringBuilder.dbl: Int
    get() = length
    set(v) { setLength(v) }
fun Int.dblAgain(): Int = dbl
private fun caseTopLevelExtensionPropertiesReadAndWrite() {
    observeGenericsOfficial(3.dbl)
    observeGenericsOfficial("abc".lastC)
    observeGenericsOfficial(3.dblAgain())
    val builder = StringBuilder("abcdef")
    builder.dbl = 3
    observeGenericsOfficial(builder.dbl)
}

private fun caseUnboundLocalExtensionReferenceReceivesExactlyOneReceiver() {
    fun String.label(): String = this
    val reference = String::label
    observeGenericsOfficial(reference("O"))
}

class ImplicitPropertyOwner(val size: Int) {
    fun contextualSize(): Int = with(listOf(1, 2, 3)) { size }
    fun List<Int>.extensionSize(): Int = size
    fun extensionSize(): Int = listOf(1, 2, 3).extensionSize()
    fun thisSize(): Int = size
    fun thisClassName(): String = javaClass.simpleName
}

class UserProperties(val length: String, val code: String, val size: Int, val javaClass: String) {
    fun read(): String = "$length:$code:$size:$javaClass"
}

fun String.extensionLength(): Int = length
fun String.extensionClassName(): String = javaClass.simpleName

private fun caseImplicitMemberPropertiesUseLeanReceiverAndActionPlans() {
    val owner = ImplicitPropertyOwner(41)
    observeGenericsOfficial(owner.contextualSize())
    observeGenericsOfficial(owner.extensionSize())
    observeGenericsOfficial(owner.thisSize())
    observeGenericsOfficial(owner.thisClassName())
    observeGenericsOfficial(with("abc") { length })
    observeGenericsOfficial("abcd".extensionLength())
    observeGenericsOfficial(with('K') { code })
    observeGenericsOfficial(with(arrayOf(1, 2, 3)) { size })
    observeGenericsOfficial(with(listOf(1, 2)) { size })
    observeGenericsOfficial(with(mapOf("a" to 1)) { size })
    observeGenericsOfficial(with(StringBuilder("x")) { javaClass.simpleName })
    observeGenericsOfficial("x".extensionClassName())
    observeGenericsOfficial(with("abc") { val length = 17; length })
    observeGenericsOfficial(with(Any()) { val javaClass = "local"; javaClass })
    observeGenericsOfficial(UserProperties("user-length", "user-code", 23, "user-class").read())
}

fun f(a: Int = 7): Int = a
fun sameArity(a: Int): Int = a
inline fun <reified T> reifiedDefault(value: T, suffix: Int = 2): T = value

private fun caseKuu2703DefaultedTopLevelCallableReference() {
    val r: () -> Int = ::f
    observeGenericsOfficial(r())

    val partial: (Int) -> Int = ::f
    observeGenericsOfficial(partial(11))

    val explicitLambda: () -> Int = { f() }
    observeGenericsOfficial(explicitLambda())

    val sameArityReference: (Int) -> Int = ::sameArity
    observeGenericsOfficial(sameArityReference(13))

    val reifiedDefaultReference: (String) -> String = ::reifiedDefault
    observeGenericsOfficial(reifiedDefaultReference("reified"))
}

private val extraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturnsRows = mutableListOf<String>()
private fun <T> observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(value: T) {
    val text = value.toString()
    extraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturnsRows.add(text)
    println(text)
}

interface ShadowValue { fun value(): Int }
fun lambdaShadow() {
    val x = 1
    fun read(): Int = x
    if (true) {
        val x = 2
        val delayed = { read() }
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(delayed())
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(x)
    }
}
fun objectShadow() {
    val x = 3
    fun read(): Int = x
    if (true) {
        val x = 4
        val delayed = object: ShadowValue { override fun value(): Int = read() }
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(delayed.value())
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(x)
    }
}
fun localChainShadow() {
    val x = 5
    fun read(): Int = x
    if (true) {
        val x = 6
        fun delayed(): Int = read()
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(delayed())
        observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(x)
    }
}

inline fun invokeLocal(block: () -> Int): Int { block(); return 99 }
fun ordinaryReturn(): Int {
    val result = invokeLocal(fun(): Int { return 5 })
    return result
}
fun counter(): () -> Int {
    var count = 0
    return fun(): Int { count++; return count }
}
fun retained(): () -> Int {
    val value = 7
    fun local(): Int = value
    return ::local
}
fun nestedReference(): () -> (() -> Int) {
    val value = 8
    fun local(): Int = value
    return { ::local }
}
interface ReadValue { fun value(): Int }
fun escapedObject(): ReadValue {
    val value = 30
    fun local(): Int = value
    return object: ReadValue { override fun value(): Int = local() }
}
class Owner(val base: Int) {
    fun create(): () -> Int {
        val extra = 2
        return fun(): Int { return base + extra }
    }
}
private fun caseLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns() {
    lambdaShadow(); objectShadow(); localChainShadow()
    val triple = fun(x: Int): Int { if (x < 0) return 0; return x * 3 }
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(triple(2)); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(triple(-2))
    val offset = 10
    val captured = fun(x: Int): Int = x + offset
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(captured(5))
    val receiver = fun Int.(): String { return "OK" }
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(1.receiver())
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(ordinaryReturn())
    var shared = 0
    val increment = fun(): Int { shared++; return shared }
    val addTen = fun(): Int { shared += 10; return shared }
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(increment()); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(addTen()); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(increment()); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(shared)
    val escaped = counter()
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(escaped()); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(escaped())
    fun factorial(n: Int): Int { if (n < 2) return 1; return n * factorial(n - 1) }
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(factorial(5))
    val initial = 2
    fun sum(n: Int): Int = if (n == 0) initial else n + sum(n - 1)
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(sum(3))
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(retained()())
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(nestedReference()()())
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(Owner(20).create()())
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(escapedObject().value())
    fun <T> same(value: T): T = value
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(same(13))
    val typed: (String) -> String = ::same
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(typed("same"))
    var seed = 4
    fun defaulted(value: Int = seed): Int = value + 1
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(defaulted()); seed = 8; observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(defaulted()); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(defaulted(9))
    fun pick(value: Int): String = "int"
    fun pick(value: String): String = "string"
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(pick(1)); observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(pick("one"))
    val throughLambda = { sum(2) }
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(throughLambda())
    observeExtraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns(listOf(1, 2, 3).map(fun(x: Int): Int { return x * x }))
}

class ImplicitReceiverFixture(val rank: Int)
class ImplicitOwnerFixture(val base: Int) {
    fun ImplicitReceiverFixture.mark(): Int = rank * 10 + base
    fun ImplicitReceiverFixture.nested(): Int = with(ImplicitReceiverFixture(3)) { mark() }
    fun ImplicitReceiverFixture.direct(): Int = mark()
    fun run(other: ImplicitReceiverFixture) {
        observeGenericsOfficial(other.nested())
        observeGenericsOfficial(other.direct())
    }
}
private fun caseImplicitMemberExtensionPrefersBoundReceiver() { ImplicitOwnerFixture(1).run(ImplicitReceiverFixture(2)) }

fun (() -> Int).callBy(label: String): String = "custom:" + label
fun KFunction<String>.callBy(label: Int): String = "reflect:" + label
fun (() -> Int).withLabel(label: String): String = "control:" + label
fun (() -> String).callBy(args: Map<String, Any?>): String = "map:" + args.size
fun <T : String> label(): T = "generic" as T
fun value(): Int = 42
fun text(): String = "member"
private fun caseCallableReferenceCallByAllowsInapplicableMemberExtensions() {
    val ref = ::value
    val control: String = ref.withLabel("x")
    val custom: String = ref.callBy("x")
    val generic: String = ref.callBy(label())
    val member: Int = ref.callBy(emptyMap())
    val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
    val erased: Any? = (ref as KFunction<*>).callBy(emptyMap())
    observeGenericsOfficial(control); observeGenericsOfficial(custom); observeGenericsOfficial(generic)
    observeGenericsOfficial(member); observeGenericsOfficial(explicit); observeGenericsOfficial(erased)
    val strings = ::text
    val fromMap: String = strings.callBy(emptyMap<String, Any?>())
    val populated: String = strings.callBy(mapOf("label" to 1))
    val memberBeforeExtension: String = strings.callBy(emptyMap())
    observeGenericsOfficial(fromMap); observeGenericsOfficial(populated); observeGenericsOfficial(memberBeforeExtension)
    observeGenericsOfficial(ref.callBy(label = "named"))
    observeGenericsOfficial(ref.callBy(args = emptyMap()))
    observeGenericsOfficial(strings.callBy(7))
    val maybe = if (value() == 42) ::value else null
    observeGenericsOfficial(maybe?.callBy("safe"))
}

typealias Count = Int
typealias Numbers<T> = List<T>
var top: Count = 2
class Box(var value: Count) { fun add(n: Count): Count = value + n }
fun twice(n: Count): Count = n * 2
private fun caseM11AliasesAndCallableReflection() {
    println(Box::class.simpleName); println(Box::class.qualifiedName)
    val b = Box(20); println(b::class.isInstance(b))
    val f = ::twice; println(f.name); println(f(21)); println(f.call(3))
    val bound = b::add; println(bound(4)); println(bound.parameters.size)
    val p = Box::value; println(p.name); println(p.get(b)); p.set(b, 30)
    val bp = b::value; println(bp.get()); bp.set(40); println(b.value)
    val t = ::top; println(t.get()); t.set(5); println(top)
    val ctor = ::Box; println(ctor(7).value)
    val numbers: Numbers<Count> = listOf(1, 2); println(numbers.size)
    println(Int::class.simpleName); println(Box::class.java.name)
}

@JvmInline value class Token(val n: Int)
abstract class M11CallableBase { abstract fun echo(v: Token): Token }
class Impl: M11CallableBase() { override fun echo(v: Token): Token = v }
class Cold { companion object { init { println("INIT") } } }
fun echo(v: Token): Token = v
fun Token.many(p0: Int = 0, p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4, p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8, p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12, p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16, p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20, p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24, p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28, p29: Int = 29, p30: Int = 30, p31: Int = 31): Token = Token(n + p31)
@JvmName("renamed") fun named(n: Int): Int = n + 1
private fun caseM11LoweredCallableSignaturesAndClassInitialization() {
    println(Cold::class.simpleName)
    val f = ::echo; println(f(Token(3))); println(f.call(Token(4)))
    val ctor = ::Token; println(ctor.name); println(ctor(5)); println(ctor.call(6))
    val renamed = ::named; println(renamed(8)); println(renamed.name)
    val base: M11CallableBase = Impl(); println(base.echo(Token(7))); println(Token(1).many())
}

private fun caseM16GenericCaptureLayoutAndNestedObjects() {
    val a = m16Box(1); val b = m16Box("text"); println(a.get()); println(b.get())
    val x = m16MutableBox(2); val y = m16MutableBox("before")
    x.set(7); y.set("after"); println(x.get()); println(y.get()); println(x.matches(7)); println(y.matches(null))
    val p = m16Nested<Int, String?>(); println(p.first(1)); println(p.second(null)); println(p.first("wrong"))
    val inner = M16Outer(4).Inner()
    val f: (Int) -> Int = inner::add; println(f(3))
    println(m16MemberReference<Int, String>()("wrong")); println(m16MemberReference<String, String>()("yes")); println(m16MemberReference<String?, String?>()(null))
    val e = 5.m16Self(); val g = "word".m16Self(); println(e.get()); println(g.get())
}
interface M16Box<T> { fun get(): T }
inline fun <reified T> m16Box(value: T): M16Box<T> = object: M16Box<T> { override fun get(): T = value }
interface M16Mutable<T> { fun get(): T; fun set(value: T); fun matches(v: Any?): Boolean }
inline fun <reified T> m16MutableBox(value: T): M16Mutable<T> {
    var current = value
    return object: M16Mutable<T> {
        override fun get(): T = current
        override fun set(value: T) { current = value }
        override fun matches(v: Any?): Boolean = v is T
    }
}
interface M16Dual { fun first(v: Any?): Boolean; fun second(v: Any?): Boolean }
inline fun <reified A, reified B> m16Nested(): M16Dual {
    val outer = object: M16Dual {
        override fun first(v: Any?): Boolean = v is A
        override fun second(v: Any?): Boolean {
            val inner = object { fun test(): Boolean = v is B }
            return inner.test()
        }
    }
    return outer
}
inline fun <reified A, reified B> m16MemberReference(): (B) -> Boolean {
    val target = object { inline fun <reified C> matches(v: C): Boolean = v is A }
    return target::matches
}
inline fun <reified T> T.m16Self(): M16Box<Any?> = object: M16Box<Any?> { override fun get(): Any? = this@m16Self }
class M16Outer(val value: Int) {
    inner class Inner { inline fun <reified T> add(n: T): Int = if (n is Int) value + n else 0 }
}

fun interface M16Action { fun run(value: String): String }
inline fun <reified T> m16Cast(v: Any?): T = v as T
inline fun <reified T> m16Identity(v: T): T = v
inline fun <reified T> m16Label(sample: T, klass: kotlin.reflect.KClass<*> = T::class): String? = klass.simpleName
inline fun <reified U> m16Factory(): (U) -> String? = ::m16Label
interface M16Names { val eager: String; fun ref(): (Any?) -> Any? }
inline fun <reified T> m16Names(): M16Names = object: M16Names {
    override val eager = T::class.java.name
    override fun ref(): (Any?) -> T = ::m16Cast
}
private fun caseM16SAMDefaultTokensAndReferenceEquality() {
    val action: M16Action = M16Action(::m16Identity); println(action.run("sam"))
    println(m16Factory<String>()("x")); println(m16Factory<Int>()(1))
    val a: (String) -> String = ::m16Identity; val b: (Int) -> Int = ::m16Identity
    println(a == b)
    val n = m16Names<Array<Int>>(); println(n.eager)
    println((n.ref()(arrayOf(1)) as Array<Int>)[0])
}

inline fun <reified T> m16RefIdentity(v: T): T = v
inline fun <reified T> m16RefDefaulted(v: T, n: Int = 2): T = v
inline fun <reified T> m16RefForward(): (Any?) -> T = ::cast
inline fun <reified T> T.m16RefToken(): String = T::class.java.name
class M16RefHolder(val n: Int) { inline fun <reified T> same(v: T): T = v }
var m16RefEvaluations = 0
fun m16RefOwner(): M16RefHolder { m16RefEvaluations++; return M16RefHolder(m16RefEvaluations) }
private fun caseM16ReifiedReferencesSpecializeAndEscape() {
    val text: (Any?) -> String = ::cast; println(text("yes"))
    val number: (Int) -> Int = ::m16RefIdentity; println(number(21))
    val nullable: (Any?) -> String? = ::cast; println(nullable(null))
    val safe: (Any?) -> Int? = ::safe; println(safe("wrong")); println(safe(42))
    val v: (Any?) -> V = ::cast; println(v(V(8)).value)
    val a: (Any?) -> Array<String> = ::cast; println(a(arrayOf("item"))[0])
    val member: (String) -> String = m16RefOwner()::same; println(member("bound")); println(m16RefEvaluations)
    val unbound: (M16RefHolder, Int) -> Int = M16RefHolder::same; println(unbound(M16RefHolder(1), 7))
    val ext: (String) -> String = String::m16RefToken; println(ext("value"))
    val bound: () -> String = "value"::m16RefToken; println(bound())
    val default: (String) -> String = ::m16RefDefaulted; println(default("default")); println(default is kotlin.reflect.KFunction<*>)
    val unit: () -> Unit = "value"::m16RefToken; unit(); println(unit is kotlin.reflect.KFunction<*>)
    println(m16RefForward<String>()("escaped")); println(m16RefForward<Int?>()(null))
    try { text(null) } catch (e: NullPointerException) { println("null") }
    try { text(1) } catch (e: ClassCastException) { println("cast") }
    println((text as kotlin.reflect.KFunction<*>).name); println((text as kotlin.reflect.KFunction<*>).isInline)
}

var DefaultedVarargEvaluations = 0
fun DefaultedVarargDefaults(): Array<String> { DefaultedVarargEvaluations++; return arrayOf("default") }
fun DefaultedVarargCount(vararg xs: String = DefaultedVarargDefaults()): Int = xs.size
fun DefaultedVarargPlain(vararg xs: String): Int = xs.size
fun DefaultedVarargNumbers(vararg xs: Int = intArrayOf(1, 2)): Int = xs.size
private fun caseDefaultedVarargCallableReferenceAdapters() {
    val f: () -> Int = ::DefaultedVarargCount
    println(DefaultedVarargEvaluations)
    println(f()); println(DefaultedVarargEvaluations)
    println(f()); println(DefaultedVarargEvaluations)
    val empty: () -> Int = ::DefaultedVarargPlain
    println(empty())
    val packed: (Array<String>) -> Int = ::DefaultedVarargCount
    println(packed(arrayOf("x", "y"))); println(DefaultedVarargEvaluations)
    val numeric: () -> Int = ::DefaultedVarargNumbers
    println(numeric())
}


fun NonReifiedTotal(a: Int = 7, b: Int = 2): Int = a + b
fun <T> NonReifiedSame(value: T, ignored: Int = 2): T = value
fun NonReifiedCount(vararg values: String): Int = values.size
fun NonReifiedSum(vararg values: Int): Int { var result = 0; for (value in values) result += value; return result }
fun <T> NonReifiedPack(vararg values: T): Array<out T> = values
fun NonReifiedCountArrays(vararg values: Array<String>): Int = values.size
fun NonReifiedCountAny(vararg values: Any): Int = values.size
fun NonReifiedIdentity(value: Int): Int = value
fun Int.NonReifiedBump(delta: Int = 2): Int = this + delta
class NonReifiedCounter(val seed: Int = 40) { fun add(value: Int = 2): Int = seed + value }
open class NonReifiedBase { open fun value(n: Int = 3): Int = n }
class NonReifiedDerived: NonReifiedBase() { override fun value(n: Int): Int = n + 10 }
var NonReifiedEvaluations = 0
fun NonReifiedOwner(): NonReifiedCounter { NonReifiedEvaluations++; return NonReifiedCounter() }
suspend fun NonReifiedLoad(value: Int = 5): Int = value + 1
fun NonReifiedLaunch(block: suspend () -> Int) {
    block.startCoroutine(object: Continuation<Int> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
    })
}
private fun caseNonReifiedCallableReferenceAdapters() {
    val zero: () -> Int = ::NonReifiedTotal
    val partial: (Int) -> Int = ::NonReifiedTotal
    println(zero()); println(partial(40)); println(zero is kotlin.reflect.KFunction<*>)
    val bound: () -> Int = NonReifiedOwner()::add
    println(NonReifiedEvaluations); println(bound()); println(bound()); println(NonReifiedEvaluations)
    val unbound: (NonReifiedCounter) -> Int = NonReifiedCounter::add
    println(unbound(NonReifiedCounter(10)))
    val constructor: () -> NonReifiedCounter = ::NonReifiedCounter
    println(constructor().seed)
    val extension: () -> Int = 40::NonReifiedBump
    val unboundExtension: (Int) -> Int = Int::NonReifiedBump
    println(extension()); println(unboundExtension(20))
    val inherited: () -> Int = NonReifiedDerived()::value
    println(inherited())
    val generic: (String) -> String = ::NonReifiedSame
    println(generic("generic"))
    val unit: (Int, Int) -> Unit = ::NonReifiedTotal
    unit(1, 2); println(unit is kotlin.reflect.KFunction<*>)
    val empty: () -> Int = ::NonReifiedCount
    val scalar: (String) -> Int = ::NonReifiedCount
    val many: (String, String) -> Int = ::NonReifiedCount
    val packed: (Array<String>) -> Int = ::NonReifiedCount
    println(empty()); println(scalar("x")); println(many("x", "y")); println(packed(arrayOf("x", "y", "z")))
    val numbers: (Int, Int) -> Int = ::NonReifiedSum
    println(numbers(20, 22))
    val genericArray: (String) -> Array<out String> = ::NonReifiedPack
    val boxedArray: (Int) -> Array<out Int> = ::NonReifiedPack
    println(genericArray("x").javaClass.name); println(boxedArray(1).javaClass.name)
    val arrays: (Array<out Array<String>>) -> Int = ::NonReifiedCountArrays
    println(arrays(arrayOf(arrayOf("x"))))
    val varargUnit: (String) -> Unit = ::NonReifiedCount
    varargUnit("x"); println(varargUnit is kotlin.reflect.KFunction<*>)
    val converted: suspend () -> Int = ::NonReifiedTotal
    val suspending: suspend () -> Int = ::NonReifiedLoad
    println(converted is kotlin.reflect.KFunction<*>)
    NonReifiedLaunch(converted); NonReifiedLaunch(suspending)
    val packedUnit: (Array<Any>) -> Unit = ::NonReifiedCountAny
    val scalarUnit: (Any) -> Unit = ::NonReifiedCountAny
    val scalarUnitAgain: (Any) -> Unit = ::NonReifiedCountAny
    println(packedUnit == scalarUnit)
    println(scalarUnit == scalarUnitAgain)
    println(packedUnit is kotlin.reflect.KFunction<*>)
    val direct: suspend (Int) -> Int = ::NonReifiedIdentity
    println(direct is kotlin.reflect.KFunction<*>)
    NonReifiedLaunch { direct(42) }
}

private class ExplicitArgumentTraceScope(val value: String)

context(scope: ExplicitArgumentTraceScope)
private fun explicitArgumentTrace(value: String?, suffix: String): String =
    scope.value + ":" + value + ":" + suffix

private fun explicitArgumentScope(): ExplicitArgumentTraceScope {
    println("context")
    return ExplicitArgumentTraceScope("scope")
}

private fun explicitArgumentValue(): String {
    println("value")
    return "v"
}

private fun explicitArgumentSuffix(): String {
    println("suffix")
    return "s"
}

private fun caseContextAndRegularArgumentOrder() {
    with(explicitArgumentScope()) {
        println(explicitArgumentTrace(value = explicitArgumentValue(), suffix = explicitArgumentSuffix()))
        println(explicitArgumentTrace(suffix = explicitArgumentSuffix(), value = null))
    }
}

fun main() {
    println("[context_and_regular_argument_order]")
    caseContextAndRegularArgumentOrder()
    caseInheritedGenericDefaultReferenceAdapters()
    caseInheritedOnlyGenericDefaultReferenceAdapters()
    println("[m16_reified_references_specialize_and_escape]")
    caseM16ReifiedReferencesSpecializeAndEscape()
    println("[m16_generic_capture_layout]")
    caseM16GenericCaptureLayoutAndNestedObjects()
    println("[m16_sam_default_tokens_and_reference_equality]")
    caseM16SAMDefaultTokensAndReferenceEquality()
    println("[m11_aliases_callable_reflection]")
    caseM11AliasesAndCallableReflection()
    println("[m11_callable_signatures_class_init]")
    caseM11LoweredCallableSignaturesAndClassInitialization()
    println("[localFunctionCapturesKeepReceiversAndSharedCell]")
    officialGenericsResults.clear()
    caseLocalFunctionCapturesKeepReceiversAndSharedCell()
    check(officialGenericsResults == listOf(
        "31", "33", "36"
    ))
    println("[m15_escaping_reified_closures]")
    officialGenericsResults.clear()
    caseM15EscapingReifiedClosures()
    check(officialGenericsResults == listOf(
        "true", "false", "false", "true", "true",
        "false", "7", "null", "java.lang.Integer", "[Ljava.lang.String;",
        "null cast", "bad cast", "[Ljava.lang.Integer;", "true", "true",
        "false"
    ))
    println("[type_check_and_cast_routes_evaluate_their_source_once]")
    officialGenericsResults.clear()
    caseTypeCheckAndCastRoutesEvaluateTheirSourceOnce()
    check(officialGenericsResults == listOf(
        "text", "1", "true", "2", "true",
        "3", "null cannot be cast to non-null type kotlin.String", "4", "true", "5",
        "true", "6", "true", "7"
    ))
    println("[localNominalCapturesShareMutableDirectAndUnitStorage]")
    officialGenericsResults.clear()
    caseLocalNominalCapturesShareMutableDirectAndUnitStorage()
    check(officialGenericsResults == listOf(
        "3|4|true", "3"
    ))
    println("[m15ReifiedOperationsAndForwarding]")
    officialGenericsResults.clear()
    caseM15ReifiedOperationsAndForwarding()
    check(officialGenericsResults == listOf(
        "true", "false", "true", "false", "21", "null",
        "text", "Int", "java.lang.Integer", "java.lang.String", "2", "item",
        "[Ljava.lang.String;", "[Ljava.lang.Integer;", "true", "true", "false", "true",
        "V(value=8)", "9", "cast"
    ))
    println("[m16AnonymousObjectsCaptureRuntimeTypes]")
    officialGenericsResults.clear()
    caseM16AnonymousObjectsCaptureRuntimeTypes()
    check(officialGenericsResults == listOf(
        "false", "true", "true", "java.lang.Integer", "java.lang.String", "true",
        "false", "false", "true", "7", "null", "null",
        "[Ljava.lang.Integer;", "[Ljava.lang.String;", "true", "true", "null", "cast",
        "9", "text", "false", "true"
    ))
    println("[member_extension_properties_keep_both_receivers]")
    caseOutputRegressionMemberExtensionProperties()
    println("[result_map_preserves_unconstrained_lambda_result]")
    caseOutputRegressionResultMapInference()
    println("[topLevelExtensionPropertiesReadAndWrite]")
    officialGenericsResults.clear()
    caseTopLevelExtensionPropertiesReadAndWrite()
    check(officialGenericsResults == listOf(
        "6", "c", "6", "3"
    ))
    println("[unboundLocalExtensionReferenceReceivesExactlyOneReceiver]")
    officialGenericsResults.clear()
    caseUnboundLocalExtensionReferenceReceivesExactlyOneReceiver()
    check(officialGenericsResults == listOf(
        "O"
    ))
    println("[implicitMemberPropertiesUseLeanReceiverAndActionPlans]")
    officialGenericsResults.clear()
    caseImplicitMemberPropertiesUseLeanReceiverAndActionPlans()
    check(officialGenericsResults == listOf(
        "3", "3", "41", "ImplicitPropertyOwner", "3", "4",
        "75", "3", "2", "1", "StringBuilder", "String",
        "17", "local", "user-length:user-code:23:user-class"
    ))
    println("[kuu2703DefaultedTopLevelCallableReference]")
    officialGenericsResults.clear()
    caseKuu2703DefaultedTopLevelCallableReference()
    check(officialGenericsResults == listOf(
        "7", "11", "7", "13", "reified"
    ))
    println("[localFunctionsPreserveEnvironmentsRecursionAndNormalReturns]")
    extraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturnsRows.clear()
    caseLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturns()
    check(extraLocalFunctionsPreserveEnvironmentsRecursionAndNormalReturnsRows == listOf("1", "2", "3", "4", "5", "6", "6", "0", "15", "OK", "99", "1", "11", "12", "12", "1", "2", "120", "8", "7", "8", "22", "30", "13", "same", "5", "9", "10", "int", "string", "5", "[1, 4, 9]"))
    println("[implicitMemberExtensionPrefersTheBoundReceiverOverTheFunctionReceiver]")
    officialGenericsResults.clear()
    caseImplicitMemberExtensionPrefersBoundReceiver()
    check(officialGenericsResults == listOf("31", "21"))
    println("[callableReferenceCallByAllowsInapplicableMemberExtensions]")
    officialGenericsResults.clear()
    caseCallableReferenceCallByAllowsInapplicableMemberExtensions()
    check(officialGenericsResults == listOf("control:x", "custom:x", "custom:generic", "42", "42", "42", "map:0", "map:1", "member", "custom:named", "42", "reflect:7", "custom:safe"))
    println("[defaultedVarargCallableReferenceAdapters]")
    caseDefaultedVarargCallableReferenceAdapters()
    println("[nonReifiedCallableReferenceAdapters]")
    caseNonReifiedCallableReferenceAdapters()
}

class OutputRegressionFormatter(private val prefix: String) {
    private var stored = 0
    private val String.label get() = prefix + this
    private var String.total: Int
        get() = prefix.length + length
        set(value) { stored = value + length }
    private val String.display get() = label + "=" + total

    fun format(text: String?): String? = text?.display
    fun update(text: String) {
        text.total += 4
        println(stored)
    }
}

private fun caseOutputRegressionMemberExtensionProperties() {
    val formatter = OutputRegressionFormatter("> ")
    println(formatter.format("abc"))
    println(formatter.format(null))
    formatter.update("abc")
}

interface OutputRegressionOutcome { val message: String }
class OutputRegressionValue(override val message: String) : OutputRegressionOutcome
fun outputRegressionExecute() {}

fun outputRegressionAnalyze(run: Boolean): OutputRegressionOutcome {
    return if (run) {
        runCatching { outputRegressionExecute() }
            .map { OutputRegressionValue("success") }
            .getOrElse { OutputRegressionValue("failure") }
    } else OutputRegressionValue("skipped")
}

private fun caseOutputRegressionResultMapInference() {
    println(outputRegressionAnalyze(true).message)
    println(outputRegressionAnalyze(false).message)
}

interface DefaultAdapterOverrideApi<T> { fun number(input: T, suffix: String = "!"): String }
open class DefaultAdapterOverrideIntBase { open fun number(input: Int, suffix: String): String = "$input$suffix" }
// Declared overrides isolate adapter boxing from inherited bridge generation.
class DefaultAdapterOverrideIntLeaf: DefaultAdapterOverrideIntBase(), DefaultAdapterOverrideApi<Int> {
    override fun number(input: Int, suffix: String): String = super.number(input, suffix)
}
open class DefaultAdapterOverrideLongBase { open fun number(input: Long, suffix: String): String = "$input$suffix" }
class DefaultAdapterOverrideLongLeaf: DefaultAdapterOverrideLongBase(), DefaultAdapterOverrideApi<Long> {
    override fun number(input: Long, suffix: String): String = super.number(input, suffix)
}
open class DefaultAdapterOverrideDoubleBase { open fun number(input: Double, suffix: String): String = "$input$suffix" }
class DefaultAdapterOverrideDoubleLeaf: DefaultAdapterOverrideDoubleBase(), DefaultAdapterOverrideApi<Double> {
    override fun number(input: Double, suffix: String): String = super.number(input, suffix)
}
private fun caseInheritedGenericDefaultReferenceAdapters() {
    val leaf = DefaultAdapterOverrideIntLeaf()
    val bound: (Int) -> String = leaf::number
    println(bound(9))
    val unbound: (DefaultAdapterOverrideIntLeaf, Int) -> String = DefaultAdapterOverrideIntLeaf::number
    println(unbound(leaf, 10))
    val api: DefaultAdapterOverrideApi<Int> = leaf
    val throughInterface: (Int) -> String = api::number
    println(throughInterface(11))
    val full: (Int, String) -> String = leaf::number
    println(full(12, "?"))
    val wideLong: (Long) -> String = DefaultAdapterOverrideLongLeaf()::number
    println(wideLong(21L))
    val wideDouble: (Double) -> String = DefaultAdapterOverrideDoubleLeaf()::number
    println(wideDouble(1.5))
}

interface DefaultAdapterInheritedApi<T> { fun number(input: T, suffix: String = "!"): String }
open class DefaultAdapterInheritedIntBase { fun number(input: Int, suffix: String): String = "$input$suffix" }
class DefaultAdapterInheritedIntLeaf: DefaultAdapterInheritedIntBase(), DefaultAdapterInheritedApi<Int>
private fun caseInheritedOnlyGenericDefaultReferenceAdapters() {
    val bound: (Int) -> String = DefaultAdapterInheritedIntLeaf()::number
    println(bound(9))
    val unbound: (DefaultAdapterInheritedIntLeaf, Int) -> String = DefaultAdapterInheritedIntLeaf::number
    println(unbound(DefaultAdapterInheritedIntLeaf(), 10))
    val full: (Int, String) -> String = DefaultAdapterInheritedIntBase()::number
    println(full(12, "?"))
}
