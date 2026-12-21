// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private val officialGenericsResults = mutableListOf<String>()

private fun <T> observeGenericsOfficial(actual: T) {
    val text = actual.toString()
    officialGenericsResults.add(text)
    println(text)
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
interface Box<T> { fun get(): T; fun matches(v: Any?): Boolean }
inline fun <reified T> box(value: T): Box<T> = object: Box<T> {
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

fun main() {
    println("[localFunctionCapturesKeepReceiversAndSharedCell]")
    officialGenericsResults.clear()
    caseLocalFunctionCapturesKeepReceiversAndSharedCell()
    check(officialGenericsResults == listOf(
        "31", "33", "36"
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
}
