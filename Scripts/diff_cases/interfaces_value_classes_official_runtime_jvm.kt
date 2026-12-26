// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private val officialNominalResults = mutableListOf<String>()

private fun <T> observeNominalOfficial(actual: T) {
    val text = actual.toString()
    officialNominalResults.add(text)
    println(text)
}

object M12ValueBounds {
    @JvmInline value class Box<T>(val value: T) {
        fun get(): T = value
        fun <R> replace(other: R): Box<R> = Box(other)
    }
    @JvmInline value class NonNull<T: Any>(val value: T)
    @JvmInline value class Numeric<T: Number>(val value: T)
    @JvmInline value class Text<T: String>(val value: T)
}

fun m98Echo(v: M12ValueBounds.Box<Int>): M12ValueBounds.Box<Int> = v
fun m98Optional(v: M12ValueBounds.Box<Int>?): M12ValueBounds.Box<Int>? = v
fun m98NonNull(v: M12ValueBounds.NonNull<String>?): M12ValueBounds.NonNull<String>? = v
fun m98Number(v: M12ValueBounds.Numeric<Int>?): M12ValueBounds.Numeric<Int>? = v
fun m98Text(v: M12ValueBounds.Text<String>?): M12ValueBounds.Text<String>? = v
fun <T> m98Identity(v: M12ValueBounds.Box<T>): M12ValueBounds.Box<T> = v
private fun caseM12GenericValueClassesAndBounds() {
    val box = M12ValueBounds.Box(21)
    observeNominalOfficial(m98Echo(box).value); observeNominalOfficial(box.get()); observeNominalOfficial(box.replace("text"))
    observeNominalOfficial(M12ValueBounds.Box<String?>(null)); observeNominalOfficial(m98Optional(null)); observeNominalOfficial(m98Optional(box))
    observeNominalOfficial(m98NonNull(null)); observeNominalOfficial(m98NonNull(M12ValueBounds.NonNull("nonnull")))
    observeNominalOfficial(m98Number(null)); observeNominalOfficial(m98Number(M12ValueBounds.Numeric(42)))
    observeNominalOfficial(m98Text(null)); observeNominalOfficial(m98Text(M12ValueBounds.Text("bounded")))
    val any: Any = box; observeNominalOfficial(any); observeNominalOfficial(any == M12ValueBounds.Box(21)); observeNominalOfficial(box.hashCode())
    val list = listOf(box); observeNominalOfficial(list[0].value); observeNominalOfficial(m98Identity(M12ValueBounds.Box(9L)).value)
    val array = M12ValueBounds.Box(intArrayOf(4, 5)); val raw: IntArray = array.value; observeNominalOfficial(raw[1])
    val read = { box.value }; observeNominalOfficial(read())
}

fun observeM14Finally() = observeNominalOfficial("finally")

object M14InlineCarriers {
    @JvmInline value class V(val value: Int) {
        inline fun apply(other: V, block: (V) -> V): V = block(other)
    }
    @JvmInline value class Wide(val value: Long)
    @JvmInline value class Box<T>(val value: T)
}

inline fun m102Transform(v: M14InlineCarriers.V = M14InlineCarriers.V(21), block: (M14InlineCarriers.V) -> M14InlineCarriers.V = { it }): M14InlineCarriers.V = block(v)
inline fun M14InlineCarriers.V.m102Plus(other: M14InlineCarriers.V = M14InlineCarriers.V(1)): M14InlineCarriers.V = M14InlineCarriers.V(value + other.value)
inline fun <T> m102Identity(v: M14InlineCarriers.Box<T>): M14InlineCarriers.Box<T> = v
inline fun m102Wide(v: M14InlineCarriers.Wide, block: (M14InlineCarriers.Wide) -> M14InlineCarriers.Wide): M14InlineCarriers.Wide = block(v)
inline fun m102Guarded(v: M14InlineCarriers.V, block: (M14InlineCarriers.V) -> M14InlineCarriers.V): M14InlineCarriers.V {
    try { return block(v) } finally { observeM14Finally() }
}
fun m102Early(): M14InlineCarriers.V { m102Guarded(M14InlineCarriers.V(7)) { return it }; return M14InlineCarriers.V(0) }
private fun caseM14InlineValueClassesAndNonLocalReturns() {
    observeNominalOfficial(m102Transform()); observeNominalOfficial(m102Transform(M14InlineCarriers.V(20)) { it.m102Plus(M14InlineCarriers.V(2)) })
    observeNominalOfficial(M14InlineCarriers.V(1).apply(M14InlineCarriers.V(42)) { it }); observeNominalOfficial(m102Identity(M14InlineCarriers.Box("generic")))
    observeNominalOfficial(m102Wide(M14InlineCarriers.Wide(20L)) { M14InlineCarriers.Wide(it.value + 2L) }); observeNominalOfficial(m102Early())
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

private object M13ArrayValueClassesFixture {
    @JvmInline value class Numbers(val value: IntArray)
    @JvmInline value class Optional(val value: IntArray?)
    @JvmInline value class Items<T>(val value: Array<T>)
    fun echo(v: Numbers): Numbers = v
    fun optional(v: Numbers?): Numbers? = v
    fun run() {
        val raw = intArrayOf(1, 2)
        val first = Numbers(raw); val second = Numbers(raw)
        observeNominalOfficial(echo(first)); observeNominalOfficial(first == second); observeNominalOfficial(first == Numbers(intArrayOf(1, 2)))
        observeNominalOfficial(first.hashCode()); observeNominalOfficial(optional(null)); observeNominalOfficial(optional(first))
        raw[0] = 3; observeNominalOfficial(first); observeNominalOfficial(first.hashCode())
        val none = Optional(null); observeNominalOfficial(none); observeNominalOfficial(none.hashCode()); observeNominalOfficial(none == Optional(null))
        val items = Items(arrayOf("a", "b")); val values: Array<String> = items.value
        observeNominalOfficial(items); observeNominalOfficial(values[1]); observeNominalOfficial(items.hashCode())
        val read = { first.value[0] }; observeNominalOfficial(read())
    }
}

private object M13NestedValueClassesFixture {
    @JvmInline value class I(val value: Int)
    @JvmInline value class S(val value: String)
    @JvmInline value class N(val value: String?)
    @JvmInline value class Outer(val value: I)
    @JvmInline value class Deep(val value: Outer)
    @JvmInline value class Text(val value: S)
    @JvmInline value class Maybe(val value: S?)
    @JvmInline value class NullText(val value: N)
    @JvmInline value class Boxed(val value: N?)
    fun echo(v: Deep): Deep = v
    fun text(v: Text?): Text? = v
    fun maybe(v: Maybe?): Maybe? = v
    fun run() {
        val v = Deep(Outer(I(21))); observeNominalOfficial(echo(v)); observeNominalOfficial(v.value.value.value)
        observeNominalOfficial(v.hashCode()); observeNominalOfficial(v == Deep(Outer(I(21))))
        val any: Any = v; observeNominalOfficial(any); observeNominalOfficial(any == v)
        observeNominalOfficial(text(null)); observeNominalOfficial(text(Text(S("ok"))))
        observeNominalOfficial(maybe(null)); observeNominalOfficial(maybe(Maybe(null))); observeNominalOfficial(maybe(Maybe(S("yes"))))
        observeNominalOfficial(NullText(N(null))); observeNominalOfficial(Boxed(null)); observeNominalOfficial(Boxed(N(null)))
        val read = { v.value.value.value }; observeNominalOfficial(read())
    }
}

private object M13WideGenericAndMultipleMaskConstructorsFixture {
    @JvmInline value class Many(val value: Int) {
        constructor(tag: Long, p0: Int = 0, p1: Int = 1, p2: Int = 2, p3: Int = 3, p4: Int = 4, p5: Int = 5, p6: Int = 6, p7: Int = 7, p8: Int = 8, p9: Int = 9, p10: Int = 10, p11: Int = 11, p12: Int = 12, p13: Int = 13, p14: Int = 14, p15: Int = 15, p16: Int = 16, p17: Int = 17, p18: Int = 18, p19: Int = 19, p20: Int = 20, p21: Int = 21, p22: Int = 22, p23: Int = 23, p24: Int = 24, p25: Int = 25, p26: Int = 26, p27: Int = 27, p28: Int = 28, p29: Int = 29, p30: Int = 30, p31: Int = 31, p32: Int = 32): this(p0 + p31 + p32)
    }
    @JvmInline value class Wide(val value: Long = 9L) {
        constructor(a: Int, b: Long = a.toLong(), c: Long = b + 2L): this(c)
    }
    @JvmInline value class Generic<T>(val value: T) {
        constructor(values: List<T>, pick: Boolean = true): this(values[0])
    }
    class Holder {
        @JvmInline value class Nested(val value: Int) {
            constructor(b: Boolean): this(if (b) 9 else 8)
        }
    }
    var count = 0
    fun fail(): Int { throw IllegalStateException("default") }
    @JvmInline value class Checked(val value: Int = fail()) { init { count++ } }
    fun run() {
        observeNominalOfficial(Many(1L, p31 = 100)); observeNominalOfficial(Wide()); observeNominalOfficial(Wide(4)); observeNominalOfficial(Wide(4, c = 20L))
        observeNominalOfficial(Generic<String>(listOf("hi")).value); observeNominalOfficial(Holder.Nested(true))
        try { Checked() } catch (e: IllegalStateException) { observeNominalOfficial(e.message) }
        observeNominalOfficial(count); val checked: Any = Checked(7); observeNominalOfficial(checked); observeNominalOfficial(count)
    }
}

fun <T> definitelyNonNullProbe(value: T & Any): T & Any = value
fun <T> definitelyNullableIdentityProbe(value: T): T = value
private fun caseDefinitelyNonNullTypeParameters() {
    println(definitelyNonNullProbe<String>("ok"))
    println(definitelyNullableIdentityProbe<String?>(null) ?: "ordinary-null")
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
    println("[m12_generic_value_classes_and_bounds]")
    officialNominalResults.clear()
    caseM12GenericValueClassesAndBounds()
    check(officialNominalResults == listOf(
        "21", "21", "Box(value=text)", "Box(value=null)", "null",
        "Box(value=21)", "null", "NonNull(value=nonnull)", "null", "Numeric(value=42)",
        "null", "Text(value=bounded)", "Box(value=21)", "true", "21",
        "21", "9", "5", "21"
    ))
    println("[m14_inline_value_classes_and_non_local_returns]")
    officialNominalResults.clear()
    caseM14InlineValueClassesAndNonLocalReturns()
    check(officialNominalResults == listOf(
        "V(value=21)", "V(value=22)", "V(value=42)", "Box(value=generic)", "Wide(value=22)",
        "finally", "V(value=7)"
    ))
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
    println("[m13ArrayValueClasses]")
    officialNominalResults.clear()
    M13ArrayValueClassesFixture.run()
    check(officialNominalResults == listOf(
        "Numbers(value=[1, 2])", "true", "false", "994", "null", "Numbers(value=[1, 2])", "Numbers(value=[3, 2])", "1056", "Optional(value=null)", "0", "true", "Items(value=[a, b])", "b", "4066", "3"
    ))
    println("[m13NestedValueClasses]")
    officialNominalResults.clear()
    M13NestedValueClassesFixture.run()
    check(officialNominalResults == listOf(
        "Deep(value=Outer(value=I(value=21)))", "21", "21", "true", "Deep(value=Outer(value=I(value=21)))", "true", "null", "Text(value=S(value=ok))", "null", "Maybe(value=null)", "Maybe(value=S(value=yes))", "NullText(value=N(value=null))", "Boxed(value=null)", "Boxed(value=N(value=null))", "21"
    ))
    println("[m13WideGenericAndMultipleMaskConstructors]")
    officialNominalResults.clear()
    M13WideGenericAndMultipleMaskConstructorsFixture.run()
    check(officialNominalResults == listOf(
        "Many(value=132)", "Wide(value=9)", "Wide(value=6)", "Wide(value=20)", "hi", "Nested(value=9)", "default", "0", "Checked(value=7)", "1"
    ))
    println("[definitelyNonNullTypeParameters]")
    caseDefinitelyNonNullTypeParameters()
}
