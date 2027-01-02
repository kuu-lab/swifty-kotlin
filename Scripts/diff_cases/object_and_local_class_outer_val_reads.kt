open class B(val base: Int) { open val op: Int get() = 1 }
class D : B(7) {
    override val op: Int get() = 2
    fun bare() = object { fun q() = base }.q()
    fun opened() = object { fun q() = op }.q()
}
interface I { val iv: Int get() = 11; fun f(): Int = object { fun q() = iv }.q() }
class Impl : I
class C(val n: Int) {
    val a: Int get() = n + 1
    var m = 20
    val x: Any = "abc"
    lateinit var li: String
    val d by lazy { 41 }
    fun nested() = object { fun q() = object { fun r() = a }.r() }.q()
    fun lambdaIn() = object { fun q() = listOf(1).map { it + a } }.q()
    fun objInit() = object { val v = a + m }.v
    fun smart(): Int { if (x is String) { return object { fun q() = x.length }.q() }; return -1 }
    fun late(): Int { li = "hello"; return object { fun q() = li.length }.q() }
    fun delegated() = object { fun q() = d }.q()
    fun inLambda() = listOf(1).map { object { fun q() = a + it }.q() }
    fun withOther() = StringBuilder("zz").run { object { fun q() = a + length }.q() }
    fun localFun(): Int { fun g() = object { fun q() = a }.q()
        return g() }
    fun localClassLambda(): Int { class L { fun q() = listOf(1).map { a + it } }; return L().q()[0] }
    fun localClassNested(): Int { class L { fun q() = object { fun r() = a + m }.r() }; return L().q() }
    fun localClassInit(): Int { class L { val v = a + m }; return L().v }
    inner class In { fun q() = object { fun r() = a + m }.r() }
    companion object { val cv = 100; fun cf() = object { fun q() = cv }.q() }
}
val top = 5
class E {
    val a: Int get() = 3
    var w = 1
    val viaInit: Int
    val viaProp: Int = object { fun q() = a + w }.q()
    init { viaInit = object { fun q() = a + w + top }.q() }
    val inGetter: Int get() = object { fun q() = a + w }.q()
    val lam = { object { fun q() = a + w }.q() }
}
class S(val s: String) { fun t() = object { fun q() = s + "!" }.q() }
fun C.ext() = object { fun q() = a + m }.q()
class M(val n: Int) {
    fun String.stored() = object { fun q() = n + length }.q()
    fun run1() = "x".stored() }
class N { val a: Int get() = 8
    inner class In { fun q() = object { fun r() = a }.r() } }
open class P(val x: Int)
class R { val a: Int get() = 9
    fun superArg(): Int { class L : P(a); return L().x }
    fun defaultArg(): Int { class L { fun q(p: Int = a) = p }; return L().q() }
    fun delegate(): Int { class L { val v by lazy { a }
        fun q() = v }; return L().q() }
    fun plain(): Int { class L { fun q() = a }; return L().q() }
    fun twoLevels() = object { fun q() = object { fun r() = a }.r() }.q() }
class G<T>(val t: T) { fun q() = object { fun r() = t }.r()
    fun local(): T { class L { fun r() = t }; return L().r() } }
class Lt { val late: Int
    var seen = 0
    init { val o = object { fun q() = late }; late = 9; seen = o.q() } }
@JvmInline value class V(val raw: Int) { fun q() = object { fun r() = raw }.r() }
class Sh { val a = 1
    fun param(a: Int) = object { fun r() = a }.r()
    fun local(): Int { val a = 5; return object { fun r() = a }.r() } }
class Pm(p: Int) { val a = 1
    val k = object { fun r() = p + a }.r() }
open class Inh { open val h: Int get() = 4
    fun q() = object : Inh() { fun r() = h }.r() }
class Smart(val any: Any, val maybe: Int?, val text: Any) {
    fun anyInt(): Int { if (any is Int) { return object { fun q() = any + 1 }.q() }; return -1 }
    fun nullable(): Int { if (maybe != null) { return object { fun q() = maybe + 1 }.q() }; return -1 }
    fun inside() = object { fun q() = if (text is String) text.length else -1 }.q()
    fun localAny(): Int { if (any is Int) { class L { fun q() = any + 2 }; return L().q() }; return -1 }
    fun localNullable(): Int { if (maybe != null) { class L { fun q() = maybe + 2 }; return L().q() }; return -1 } }
class Gs<T>(val t: T) {
    fun member(): Int { if (t is Int) { return object { fun q() = t + 1 }.q() }; return -1 } }
class None { val a = 1
    fun q() = object { fun r() = 2 }.r()
    fun local(): Int { class L { fun r() = 3 }; return L().r() } }
class Mx { val a = 1
    val Int.viaProperty: Int get() = object { fun q() = a }.q() + this
    fun Int.viaObject(): Int { val o = object { fun q() = a }; return this + o.q() }
    fun Int.viaClass(): Int { class L { fun q() = a }; return this + L().q() }
    fun show() { println(10.viaObject()); println(20.viaClass()); println(50.viaProperty) } }
class Bx<T>(val t: T) {
    fun asInt(): Int { if (t is Int) { return object { fun q() = t + 1 }.q() }; return -1 }
    fun asChar(): Char { if (t is Char) { return object { fun q() = t + 1 }.q() }; return '?' }
    fun asBoolean(): Boolean { if (t is Boolean) { return object { fun q() = !t }.q() }; return false }
    fun asDouble(): Double { if (t is Double) { return object { fun q() = t + 0.5 }.q() }; return -1.0 }
    fun asString(): Int { if (t is String) { return object { fun q() = t.length }.q() }; return -1 }
    fun inObject() = object { fun q() = if (t is Int) t + 2 else -1 }.q()
    fun inLambda() = object { fun q(): Int { if (t is Int) { return listOf(1).map { t + it }[0] }; return -1 } }.q()
    fun inWhen() = object { fun q(): Int = when { t is Int -> t + 3; else -> -1 } }.q()
}
class An(val a: Any, val n: Any?) {
    fun ofAny() = object { fun q() = if (a is Int) a + 5 else -1 }.q()
    fun ofNullableAny() = object { fun q() = if (n is Int) n + 6 else -1 }.q()
}
class Nl(val i: Int?, val s: String?) {
    fun int(): Int { if (i != null) { return object { fun q() = i + 7 }.q() }; return -1 }
    fun string(): Int { if (s != null) { return object { fun q() = s.length }.q() }; return -1 }
}
fun smartCastReads() {
    println(Bx(7).asInt())
    println(Bx('a').asChar())
    println(Bx(false).asBoolean())
    println(Bx(1.5).asDouble())
    println(Bx("word").asString())
    println(Bx(7).inObject())
    println(Bx(7).inLambda())
    println(Bx(7).inWhen())
    println(An(1, 2).ofAny())
    println(An(1, 2).ofNullableAny())
    println(Nl(3, "ab").int())
    println(Nl(3, "ab").string())
}
fun main() {
    val c = C(5)
    println(D().bare())
    println(D().opened())
    println(Impl().f())
    println(c.nested())
    println(c.lambdaIn())
    println(c.objInit())
    println(c.smart())
    println(c.late())
    println(c.delegated())
    println(c.inLambda())
    println(c.withOther())
    println(c.localFun())
    println(c.localClassLambda())
    println(c.localClassNested())
    println(c.localClassInit())
    println(c.In().q())
    println(C.cf())
    println(c.ext())
    println(E().viaProp)
    println(E().viaInit)
    println(E().inGetter)
    println(E().lam())
    println(S("k").t())
    println(M(3).run1())
    println(N().In().q())
    println(R().superArg())
    println(R().defaultArg())
    println(R().delegate())
    println(R().plain())
    println(R().twoLevels())
    println(G<Int>(12).q() + 1)
    println(G("g").local())
    println(Lt().seen)
    println(V(13).q())
    println(Sh().param(2))
    println(Sh().local())
    println(Pm(10).k)
    println(Inh().q())
    println(Smart(5, 6, "four").anyInt())
    println(Smart(5, 6, "four").nullable())
    println(Smart(5, 6, "four").inside())
    println(Smart(5, 6, "four").localAny())
    println(Smart(5, 6, "four").localNullable())
    println(Gs(7).member())
    println(None().q())
    println(None().local())
    Mx().show()
    smartCastReads()
}
