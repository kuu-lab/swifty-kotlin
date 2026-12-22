// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private val officialNominalResults = mutableListOf<String>()

private fun <T> observeNominalOfficial(actual: T) {
    val text = actual.toString()
    officialNominalResults.add(text)
    println(text)
}

private fun caseM11LocalClassAndDataClassDeclarations() {
    class Local(val v: Int)
    data class D(val x: Int)
    observeNominalOfficial(Local(3).v); observeNominalOfficial(D(1))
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
fun identity(m: Meter?): Meter? = m
fun <T> same(value: T): T = value
private fun caseM11ValueClassesBoxingDispatchAndDefaults() {
    val m = Meter(20)
    val boxed: Any = m
    observeNominalOfficial(creations); observeNominalOfficial(boxed); observeNominalOfficial(creations)
    val list = listOf(m); observeNominalOfficial(list[0].value); observeNominalOfficial(same(m).value)
    observeNominalOfficial(twice(m)); observeNominalOfficial(twice()); observeNominalOfficial(m.step()); observeNominalOfficial(m.step(3))
    val target: Measure = m
    observeNominalOfficial(target.add(Meter(2))); observeNominalOfficial(Box(m).meter.value)
    observeNominalOfficial(identity(null)); observeNominalOfficial(identity(m)); observeNominalOfficial(m == Meter(20)); observeNominalOfficial(m.hashCode())
    val capture = { m.value }; observeNominalOfficial(capture())
    val holder = object { fun read(): Int = m.value }; observeNominalOfficial(holder.read())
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

@JvmInline value class Text(val value: String)
@JvmInline value class OptionalText(val value: String?)
@JvmInline value class Wide(val value: Long)
@JvmInline value class Real(val value: Double)
fun text(v: Text?): Text? = v
fun optional(v: OptionalText?): OptionalText? = v
fun wide(v: Wide): Wide = Wide(v.value + 1L)
fun real(v: Real): Real = v
private fun caseM11ReferenceAndWideValueClasses() {
    observeNominalOfficial(text(null)); observeNominalOfficial(text(Text("hello")))
    observeNominalOfficial(optional(null)); observeNominalOfficial(optional(OptionalText(null)))
    observeNominalOfficial(wide(Wide(9000000000L))); observeNominalOfficial(real(Real(2.5)))
    val nan = Real(0.0 / 0.0)
    observeNominalOfficial(nan == Real(0.0 / 0.0)); observeNominalOfficial(Real(0.0) == Real(-0.0))
    observeNominalOfficial(Text::class.isValue); observeNominalOfficial(Wide::class.simpleName)
}

var events = 0
fun mark(n: Int): Int { events = events * 10 + n; return n }
@JvmInline value class V(val value: Int = mark(10)) {
    init { events = events * 10 + 1 }
    constructor(s: String): this(mark(if (s == "abc") 3 else 2)) { events = events * 10 + 2 }
    constructor(b: Boolean, x: Int = mark(20)): this(if (b) x else mark(30)) { events = events * 10 + 3 }
    constructor(l: Long, s: String = "ok"): this(s) { events = events * 10 + 4 }
    constructor(n: Int, b: Boolean): this(if (b) n else 0) { events = events * 10 + 5 }
}
@JvmInline value class Outer(val value: V = V()) {
    constructor(s: String): this(V(s))
}
private fun caseM13ValueConstructorsDefaultsAndInitialization() {
    observeNominalOfficial(V()); observeNominalOfficial(events); events = 0
    observeNominalOfficial(V("abc")); observeNominalOfficial(events); events = 0
    observeNominalOfficial(V(true)); observeNominalOfficial(events); events = 0
    observeNominalOfficial(V(false, x = mark(4))); observeNominalOfficial(events); events = 0
    observeNominalOfficial(V(1L)); observeNominalOfficial(events); events = 0
    observeNominalOfficial(V(8, true)); observeNominalOfficial(events); events = 0
    observeNominalOfficial(Outer()); observeNominalOfficial(events); events = 0
    val v = V(7); val any: Any = v; observeNominalOfficial(any); observeNominalOfficial(events)
    observeNominalOfficial(Outer("test").value.value)
    val ctor: (String) -> V = ::V; observeNominalOfficial(ctor("abcde"))
}

@JvmInline value class F(val value: Float)
@JvmInline value class D(val value: Double)
@JvmInline value class Items(val value: Array<String>)
@JvmInline value class Numbers(val value: IntArray)
@JvmInline value class Custom(val value: Int) {
    override fun toString(): String = "custom(" + value + ")"
}
private fun caseValueClassGeneratedSemanticsUseCarrierPolicies() {
    val negativeFloat: Any = F(-0.0f)
    val negativeDouble: Any = D(-0.0)
    val floatBox: Any = F(1.5f)
    val items: Any = Items(arrayOf("a", "b"))
    val numbers: Any = Numbers(intArrayOf(1, 2))
    val custom: Any = Custom(3)
    observeNominalOfficial(negativeFloat == F(0.0f))
    observeNominalOfficial(negativeDouble == D(0.0))
    observeNominalOfficial(floatBox.hashCode())
    observeNominalOfficial(items)
    observeNominalOfficial(items.hashCode())
    observeNominalOfficial(numbers)
    observeNominalOfficial(numbers.hashCode())
    observeNominalOfficial(custom)
}

private val freshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFieldsRows = mutableListOf<String>()
private fun <T> observeFreshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFields(value: T) {
    val text = value.toString()
    freshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFieldsRows.add(text)
    println(text)
}

interface ITest {
    companion object {
        @JvmField val x: Int = 3
    }
}
private fun caseInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFields() {
    val reference = ITest.Companion::x
    observeFreshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFields(reference.get())
}

fun main() {
    println("[m11LocalClassAndDataClassDeclarations]")
    officialNominalResults.clear()
    caseM11LocalClassAndDataClassDeclarations()
    check(officialNominalResults == listOf(
        "3", "D(x=1)"
    ))
    println("[m11ValueClassesBoxingDispatchAndDefaults]")
    officialNominalResults.clear()
    caseM11ValueClassesBoxingDispatchAndDefaults()
    check(officialNominalResults == listOf(
        "1", "Meter(value=20)", "1", "20", "20", "Meter(value=40)",
        "Meter(value=10)", "Meter(value=21)", "Meter(value=23)", "Meter(value=22)", "20", "null",
        "Meter(value=20)", "true", "20", "20", "20"
    ))
    println("[annotated_function_parameters]")
    caseAnnotatedFunctionParameters()
    println("[bodyless_companions]")
    caseBodylessCompanions()
    println("[m11ReferenceAndWideValueClasses]")
    officialNominalResults.clear()
    caseM11ReferenceAndWideValueClasses()
    check(officialNominalResults == listOf(
        "null", "Text(value=hello)", "null", "OptionalText(value=null)", "Wide(value=9000000001)", "Real(value=2.5)",
        "true", "false", "true", "Wide"
    ))
    println("[m13ValueConstructorsDefaultsAndInitialization]")
    officialNominalResults.clear()
    caseM13ValueConstructorsDefaultsAndInitialization()
    check(officialNominalResults == listOf(
        "V(value=10)", "101", "V(value=3)", "312", "V(value=20)", "2013",
        "V(value=30)", "7013", "V(value=2)", "2124", "V(value=8)", "15",
        "Outer(value=V(value=10))", "101", "V(value=7)", "1", "2", "V(value=2)"
    ))
    println("[valueClassGeneratedSemanticsUseCarrierPolicies]")
    officialNominalResults.clear()
    caseValueClassGeneratedSemanticsUseCarrierPolicies()
    check(officialNominalResults == listOf(
        "false", "false", "1069547520", "Items(value=[a, b])", "4066", "Numbers(value=[1, 2])",
        "994", "custom(3)"
    ))
    println("[interfaceCompanionJvmFieldPropertyReferencesReadOwnerFields]")
    freshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFieldsRows.clear()
    caseInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFields()
    check(freshInterfaceCompanionJvmFieldPropertyReferencesReadOwnerFieldsRows == listOf("3"))
}
