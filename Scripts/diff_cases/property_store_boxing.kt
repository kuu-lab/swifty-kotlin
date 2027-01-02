class Box<T>(var v: T)
class Bounded<T : Number>(var v: T)
class Holder {
    var any: Any = 0
    var nullableAny: Any? = null
    var number: Number = 0
    var comparable: Comparable<Char> = 'a'
    var nullableComparable: Comparable<Char>? = null
    lateinit var late: Any
    var initialized: Any = 'i'
    var fromInit: Any
    var custom: Any = 0
        set(value) { field = value }
    init { fromInit = 'n' }
    fun assignInside(x: Any) {
        if (x is Int) {
            any = x
            this.nullableAny = x
        }
    }
}
object Single { var any: Any = 0 }
open class Base<T>(var v: T)
class Sub : Base<Boolean>(true)
@JvmInline value class Id(val raw: Long)
class Unboxed {
    var text: String = ""
    var id: Id = Id(0)
    var optionalId: Id? = null
    var unsigned: UInt = 0u
    var wide: ULong = 0uL
    var items: List<Int> = emptyList()
}
class Delegated { var any: Any by mutable(0) }
class mutable(private var held: Any) {
    operator fun getValue(owner: Any?, property: kotlin.reflect.KProperty<*>): Any = held
    operator fun setValue(owner: Any?, property: kotlin.reflect.KProperty<*>, value: Any) { held = value }
}
var top: Any = 't'

fun <T> show(b: Box<T>) = println(b.v)

fun main() {
    println("[property_store_boxing]")
    val flag = Box(true); flag.v = false; show(flag)
    val read: Boolean = flag.v; println(read)
    val char = Box('a'); char.v = 'q'; show(char)
    val double = Box(1.0); double.v = 2.5; show(double)
    val optional = Box<Char?>(null); optional.v = 'o'; show(optional)
    val anyBox = Box<Any>(0); anyBox.v = 'y'; show(anyBox)
    val bounded = Bounded<Number>(0); bounded.v = 1.5; println(bounded.v)
    val h = Holder()
    println(h.initialized)
    println(h.fromInit)
    h.any = 'q'; println(h.any)
    h.nullableAny = true; println(h.nullableAny)
    h.number = 3.5; println(h.number)
    h.comparable = 'c'; println(h.comparable)
    h.nullableComparable = 'd'; println(h.nullableComparable)
    h.late = 'l'; println(h.late)
    h.custom = 'u'; println(h.custom)
    val maybe: Holder? = h; maybe?.any = false; println(h.any)
    with(h) { any = 'w' }; println(h.any)
    h.assignInside(7); println(h.any); println(h.nullableAny)
    val boxed: Any = 'b'; h.any = boxed; println(h.any); println(h.any == boxed)
    Single.any = 'z'; println(Single.any)
    val sub = Sub(); sub.v = false; println(sub.v)
    h.any = Id(5); println(h.any)
    val u = Unboxed()
    u.text = "s"; println(u.text)
    u.id = Id(6); println(u.id.raw)
    u.optionalId = Id(7); println(u.optionalId)
    u.unsigned = 4000000000u; println(u.unsigned)
    u.wide = 5uL; println(u.wide)
    u.items = listOf(1); println(u.items)
    h.any = 4000000000u; println(h.any)
    h.any = "t"; println(h.any)
    h.any = u.items; println(h.any === u.items)
    val d = Delegated(); d.any = 'g'; println(d.any)
    top = 'm'; println(top)
    val literal = object { var any: Any = 0 }; literal.any = 'k'; println(literal.any)
}
