// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve own and official JVM value-class carriers and generated names.
// DIFF_JVM_RUNTIME_PARITY: class

@JvmInline value class Box<T>(val value: T) {
    fun get(): T = value
    fun <R> replace(other: R): Box<R> = Box(other)
}
@JvmInline value class NonNull<T: Any>(val value: T)
@JvmInline value class Numeric<T: Number>(val value: T)
@JvmInline value class Text<T: String>(val value: T)
fun echo(v: Box<Int>): Box<Int> = v
fun optional(v: Box<Int>?): Box<Int>? = v
fun nonNull(v: NonNull<String>?): NonNull<String>? = v
fun number(v: Numeric<Int>?): Numeric<Int>? = v
fun text(v: Text<String>?): Text<String>? = v
fun <T> identity(v: Box<T>): Box<T> = v
private fun caseOwnedM12GenericValueClassesAndBounds() {
    val box = Box(21)
    println(echo(box).value); println(box.get()); println(box.replace("text"))
    println(Box<String?>(null)); println(optional(null)); println(optional(box))
    println(nonNull(null)); println(nonNull(NonNull("nonnull")))
    println(number(null)); println(number(Numeric(42)))
    println(text(null)); println(text(Text("bounded")))
    val any: Any = box; println(any); println(any == Box(21)); println(box.hashCode())
    val list = listOf(box); println(list[0].value); println(identity(Box(9L)).value)
    val array = Box(intArrayOf(4, 5)); val raw: IntArray = array.value; println(raw[1])
    val read = { box.value }; println(read())
}

object OwnedNestedTypes {
    @JvmInline value class I(val value: Int)
    @JvmInline value class S(val value: String)
    @JvmInline value class N(val value: String?)
    @JvmInline value class Outer(val value: I)
    @JvmInline value class Deep(val value: Outer)
    @JvmInline value class Text(val value: S)
    @JvmInline value class Maybe(val value: S?)
    @JvmInline value class NullText(val value: N)
    @JvmInline value class Boxed(val value: N?)
}
fun ownedNestedEcho(v: OwnedNestedTypes.Deep): OwnedNestedTypes.Deep = v
fun ownedNestedText(v: OwnedNestedTypes.Text?): OwnedNestedTypes.Text? = v
fun ownedNestedMaybe(v: OwnedNestedTypes.Maybe?): OwnedNestedTypes.Maybe? = v
private fun caseOwnedM13NestedValueClasses() {
    val v = OwnedNestedTypes.Deep(OwnedNestedTypes.Outer(OwnedNestedTypes.I(21))); println(ownedNestedEcho(v)); println(v.value.value.value)
    println(v.hashCode()); println(v == OwnedNestedTypes.Deep(OwnedNestedTypes.Outer(OwnedNestedTypes.I(21))))
    val any: Any = v; println(any); println(any == v)
    println(ownedNestedText(null)); println(ownedNestedText(OwnedNestedTypes.Text(OwnedNestedTypes.S("ok"))))
    println(ownedNestedMaybe(null)); println(ownedNestedMaybe(OwnedNestedTypes.Maybe(null))); println(ownedNestedMaybe(OwnedNestedTypes.Maybe(OwnedNestedTypes.S("yes"))))
    println(OwnedNestedTypes.NullText(OwnedNestedTypes.N(null))); println(OwnedNestedTypes.Boxed(null)); println(OwnedNestedTypes.Boxed(OwnedNestedTypes.N(null)))
    val read = { v.value.value.value }; println(read())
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
private fun caseOwnedM13ValueConstructorsDefaultsAndInitialization() {
    println(V()); println(events); events = 0
    println(V("abc")); println(events); events = 0
    println(V(true)); println(events); events = 0
    println(V(false, x = mark(4))); println(events); events = 0
    println(V(1L)); println(events); events = 0
    println(V(8, true)); println(events); events = 0
    println(Outer()); println(events); events = 0
    val v = V(7); val any: Any = v; println(any); println(events)
    println(Outer("test").value.value)
    val ctor: (String) -> V = ::V; println(ctor("abcde"))
}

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
private class UnsignedConstructorOnly(val value: UInt)
private class ValueConstructorCarrier(val amount: Wide, val unsigned: UInt, val text: String = "default")

private fun caseOwnedM13WideGenericAndMultipleMaskConstructors() {
    println(UnsignedConstructorOnly(42u).value)
    val carrier = ValueConstructorCarrier(Wide(4294967297L), 7u)
    println(carrier.amount.value)
    println(carrier.unsigned)
    println(carrier.text)
    val boxed: Any = Wide(4, c = 20L)
    println(boxed)
    println(Many(1L, p31 = 100)); println(Wide()); println(Wide(4)); println(Wide(4, c = 20L))
    println(Generic<String>(listOf("hi")).value); println(Holder.Nested(true))
    try { Checked() } catch (e: IllegalStateException) { println(e.message) }
    println(count); val checked: Any = Checked(7); println(checked); println(count)
}

object OwnedInlineTypes {
    @JvmInline value class V(val value: Int) {
        inline fun apply(other: V, block: (V) -> V): V = block(other)
    }
    @JvmInline value class Wide(val value: Long)
    @JvmInline value class Box<T>(val value: T)
}
inline fun transform(v: OwnedInlineTypes.V = OwnedInlineTypes.V(21), block: (OwnedInlineTypes.V) -> OwnedInlineTypes.V = { it }): OwnedInlineTypes.V = block(v)
inline fun OwnedInlineTypes.V.plus(other: OwnedInlineTypes.V = OwnedInlineTypes.V(1)): OwnedInlineTypes.V = OwnedInlineTypes.V(value + other.value)
inline fun <T> ownedInlineIdentity(v: OwnedInlineTypes.Box<T>): OwnedInlineTypes.Box<T> = v
inline fun ownedInlineWide(v: OwnedInlineTypes.Wide, block: (OwnedInlineTypes.Wide) -> OwnedInlineTypes.Wide): OwnedInlineTypes.Wide = block(v)
inline fun guarded(v: OwnedInlineTypes.V, block: (OwnedInlineTypes.V) -> OwnedInlineTypes.V): OwnedInlineTypes.V {
    try { return block(v) } finally { println("finally") }
}
fun early(): OwnedInlineTypes.V { guarded(OwnedInlineTypes.V(7)) { return it }; return OwnedInlineTypes.V(0) }
private fun caseOwnedM14InlineValueClassesAndNonLocalReturns() {
    println(transform()); println(transform(OwnedInlineTypes.V(20)) { it.plus(OwnedInlineTypes.V(2)) })
    println(OwnedInlineTypes.V(1).apply(OwnedInlineTypes.V(42)) { it }); println(ownedInlineIdentity(OwnedInlineTypes.Box("generic")))
    println(ownedInlineWide(OwnedInlineTypes.Wide(20L)) { OwnedInlineTypes.Wide(it.value + 2L) }); println(early())
}

@JvmInline private value class PolicyFloat(val value: Float)
@JvmInline private value class PolicyDouble(val value: Double)

private fun caseValueSemanticsPolicyCarriers() {
    val f1: Any = PolicyFloat(Float.NaN)
    val f2: Any = PolicyFloat(Float.NaN)
    println(f1 == f2)
    println(f1.hashCode() == f2.hashCode())
    println(PolicyFloat(-0.0f) == PolicyFloat(0.0f))
    println(PolicyFloat(1.25f).hashCode())
    println(PolicyFloat(1.25f))
    val d1: Any = PolicyDouble(Double.NaN)
    val d2: Any = PolicyDouble(Double.NaN)
    println(d1 == d2)
    println(d1.hashCode() == d2.hashCode())
    println(PolicyDouble(-0.0) == PolicyDouble(0.0))
    println(PolicyDouble(-2.5).hashCode())
    println(PolicyDouble(-2.5))
}

fun main() {
    println("[value_semantics_policy_carriers]")
    caseValueSemanticsPolicyCarriers()
    println("[owned_m12_generic_value_classes_and_bounds]")
    caseOwnedM12GenericValueClassesAndBounds()
    println("[owned_m13_nested_value_classes]")
    caseOwnedM13NestedValueClasses()
    println("[owned_m13_value_constructors_defaults_and_initialization]")
    caseOwnedM13ValueConstructorsDefaultsAndInitialization()
    println("[owned_m13_wide_generic_and_multiple_mask_constructors]")
    caseOwnedM13WideGenericAndMultipleMaskConstructors()
    println("[owned_m14_inline_value_classes_and_non_local_returns]")
    caseOwnedM14InlineValueClassesAndNonLocalReturns()
}
