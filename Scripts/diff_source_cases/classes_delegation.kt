import kotlin.collections.AbstractIterator

// KUU-2272: local subclasses must initialize captures inherited from a local base.
fun foo(s: String): String {
    open class Local {
        fun f() = s
    }
    open class Derived : Local() {
        fun g() = f()
    }
    return Derived().g()
}

fun box(): String = foo("OK")

fun minimalLocalHierarchy(): String {
    val s = "OK"
    open class Local {
        fun f() = s
    }
    class Derived : Local()
    return Derived().f()
}

fun localCaptureWithoutInheritance(): String {
    val s = "OK"
    class Local {
        fun f() = s
    }
    return Local().f()
}

fun inheritedCaptureAcrossSeveralLevels(): String {
    val first = "O"
    val second = "K"
    open class Base {
        fun firstPart() = first
    }
    open class Middle : Base()
    class Derived : Middle() {
        fun secondPart() = second
    }
    val instance = Derived()
    return instance.firstPart() + instance.secondPart()
}

fun inheritedCaptureSurvivesShadowing(): String {
    val value = "base"
    open class Base {
        fun capturedValue() = value
    }
    class Derived(val value: String) : Base()
    val instance = Derived("derived")
    return instance.capturedValue() + "|" + instance.value
}

open class TopLevelBase(val value: String) {
    fun textValue() = value
}

fun localSubclassOfTopLevelBase(): String {
    val value = "OK"
    class Derived : TopLevelBase(value)
    return Derived().textValue()
}

class StoredValueIterator(private val v: Int) : AbstractIterator<Int>() {
    private var used = false
    override fun computeNext() {
        if (used) done() else { used = true; setNext(v) }
    }
}

private fun storedIteratorValue() {
    val it = StoredValueIterator(42)
    while (it.hasNext()) println(it.next())
}

abstract class NullableSlot<T> {
    private var value: T? = null

    fun store(next: T) {
        value = next
    }

    @Suppress("UNCHECKED_CAST")
    fun load(): T {
        val result = value as T
        value = null
        return result
    }
}

class IntSlot : NullableSlot<Int>()
class LongSlot : NullableSlot<Long>()
class StringSlot : NullableSlot<String>()
class BooleanSlot : NullableSlot<Boolean>()
class NullableStringSlot : NullableSlot<String?>()

class Label(val text: String)
class LabelSlot : NullableSlot<Label>()

class OneShot(private val value: Int) : AbstractIterator<Int>() {
    private var used = false

    override fun computeNext() {
        if (used) {
            done()
        } else {
            used = true
            setNext(value)
        }
    }
}

private fun genericNullableFields() {
    val iterator = OneShot(42)
    while (iterator.hasNext()) {
        println(iterator.next())
    }

    val ints = IntSlot()
    ints.store(42)
    println(ints.load())
    ints.store(7)
    println(ints.load())

    val longs = LongSlot()
    longs.store(9000000000L)
    println(longs.load())

    val strings = StringSlot()
    strings.store("source")
    println(strings.load().length)

    val booleans = BooleanSlot()
    booleans.store(true)
    println(booleans.load())

    val nullable = NullableStringSlot()
    nullable.store(null)
    println(nullable.load() == null)
    nullable.store("nullable-value")
    println(nullable.load()?.length)

    val labels = LabelSlot()
    labels.store(Label("member"))
    println(labels.load().text)
}

// KUU-1966: a nested singleton's String override must satisfy the erased T-return ABI.
abstract class GT<T : Any> {
    abstract fun conv(s: String): T
    abstract fun name(): String
    abstract fun num(): Int
}
class Holder { object S : GT<String>() {
    override fun conv(s: String) = s
    override fun name() = "objname"
    override fun num() = 7
} }
private fun nestedSingletonGenericReturn() {
    val b: GT<String> = Holder.S
    println("conv=${b.conv("hi")}")
    println("name=${b.name()}")
    println("num=${b.num()}")
}

// KUU-1966: direct, erased, and container calls across singleton declaration shapes.
abstract class Converter<T : Any> {
    abstract fun conv(s: String): T
}
interface Echo<T> {
    fun echo(value: T): T
}
abstract class PlainConverter {
    abstract fun conv(s: String): String
}
enum class Choice { FIRST, SECOND }
class Converters {
    object Text : Converter<String>() {
        override fun conv(s: String) = s
    }
    object Number : Converter<Int>() {
        override fun conv(s: String) = s.toInt()
    }
    object Flag : Converter<Boolean>() {
        override fun conv(s: String) = s == "yes"
    }
    object EnumValue : Converter<Choice>() {
        override fun conv(s: String) = Choice.SECOND
    }
    object PairValue : Converter<Pair<String, Int>>() {
        override fun conv(s: String) = Pair(s, 7)
    }
    object TextEcho : Echo<String> {
        override fun echo(value: String) = value
    }
    object IntEcho : Echo<Int> {
        override fun echo(value: Int) = value + 1
    }
    object Plain : PlainConverter() {
        override fun conv(s: String) = s
    }
    class Nested : Converter<String>() {
        override fun conv(s: String) = s
    }
}
object TopText : Converter<String>() {
    override fun conv(s: String) = s
}
object OuterObject {
    object Text : Converter<String>() {
        override fun conv(s: String) = s
    }
}
class Parsed<T : Any>(val type: Converter<T>) {
    var value: T? = null
    fun save(s: String) { value = type.conv(s) }
}
fun <T : Any> convert(type: Converter<T>, s: String): T = type.conv(s)
private fun nestedObjectReturnMatrix() {
    println(Converters.Text.conv("direct"))
    val text: Converter<String> = Converters.Text
    println(text.conv("base"))
    println(convert(Converters.Text, "generic"))
    val parsed = Parsed(Converters.Text)
    parsed.save("in.txt")
    println(parsed.value)
    val number: Converter<Int> = Converters.Number
    println(number.conv("42"))
    println(convert(Converters.Number, "43"))
    val flag: Converter<Boolean> = Converters.Flag
    println(flag.conv("yes"))
    println(convert(Converters.Flag, "no"))
    val enumValue: Converter<Choice> = Converters.EnumValue
    println(enumValue.conv("enum"))
    val pairValue: Converter<Pair<String, Int>> = Converters.PairValue
    val pair = pairValue.conv("pair")
    println("${pair.first}:${pair.second}")
    val echo: Echo<String> = Converters.TextEcho
    println(echo.echo("echo"))
    val intEcho: Echo<Int> = Converters.IntEcho
    println(intEcho.echo(7))
    val plain: PlainConverter = Converters.Plain
    println(plain.conv("plain"))
    val nested: Converter<String> = Converters.Nested()
    println(nested.conv("nested-class"))
    val top: Converter<String> = TopText
    println(top.conv("top"))
    val objectNested: Converter<String> = OuterObject.Text
    println(objectNested.conv("object-nested"))
}

// KUU-947: block-bodied interface methods must be executable defaults.
interface I {
    fun f(): Int { return 1 }
}

class C : I

class Override : I {
    override fun f(): Int = 7
}

interface Child : I {
    override fun f(): Int { return 3 }
}

open class Base : Child
class Derived : Base()

fun invoke(value: I): Int = value.f()

interface Operations {
    fun read(): Int
    fun compute(value: Int): Int { return read() + value }
    fun label(name: String): String { return "$name:${compute(1)}" }
}

class Implementation : Operations {
    override fun read(): Int = 40
}

private fun dispatchInterfaceBodies() {
    println(C().f())
    println(invoke(C()))
    println(invoke(Override()))
    println(Derived().f())
    println(invoke(Derived()))
    println(invoke(object : I {}))

    val operations: Operations = Implementation()
    println(operations.compute(2))
    println(operations.label("total"))
    println(Implementation().compute(3))
}

class CopySet : HashSet<Int>(listOf(1, 2))
class ParameterCopy(elements: Collection<Int>) : HashSet<Int>(elements) {
    val initialSize = size
}
class SecondaryCopy : HashSet<Int> {
    constructor(elements: Collection<Int>) : super(elements)
    constructor() : this(listOf(4, 4, 5))
}
class CapacitySet(capacity: Int) : HashSet<Int>(capacity)
class FactorSet(capacity: Int, factor: Float) :
    HashSet<Int>(capacity, factor)

private fun hashSetSuperConstructors() {
    val values = CopySet()
    println(values.size)
    println(values.contains(1))
    println(values.contains(2))

    val source = mutableListOf(1, 2, 2)
    val copy = ParameterCopy(source)
    println(copy.initialSize)
    source.add(3)
    println(copy.contains(3))
    copy.add(4)
    println(source.contains(4))
    println(copy.size)
    println(ParameterCopy(emptyList()).size)
    println(SecondaryCopy().size)
    println(SecondaryCopy(listOf(8, 8)).contains(8))

    val capacity = CapacitySet(0)
    println(capacity.size)
    capacity.add(7)
    println(capacity.contains(7))
    println(CapacitySet(16).size)
    println(FactorSet(0, 0.75f).size)
    println(FactorSet(16, Float.POSITIVE_INFINITY).size)
    try { CapacitySet(-1); println("accepted negative capacity") }
    catch (e: IllegalArgumentException) { println("rejected negative capacity") }
    try { FactorSet(-1, 0.75f); println("accepted negative factor capacity") }
    catch (e: IllegalArgumentException) { println("rejected negative factor capacity") }
    try { FactorSet(1, 0f); println("accepted zero factor") }
    catch (e: IllegalArgumentException) { println("rejected zero factor") }
    try { FactorSet(1, -1f); println("accepted negative factor") }
    catch (e: IllegalArgumentException) { println("rejected negative factor") }
    try { FactorSet(1, Float.NaN); println("accepted NaN factor") }
    catch (e: IllegalArgumentException) { println("rejected NaN factor") }

    println(HashSet(listOf(1, 2, 2)).size)
    println(HashSet<Int>(8, 0.75f).size)
    println(LinkedHashSet(listOf(1, 2, 2)).size)
}

fun main() {
    println(box())
    println(minimalLocalHierarchy())
    println(localCaptureWithoutInheritance())
    println(inheritedCaptureAcrossSeveralLevels())
    println(inheritedCaptureSurvivesShadowing())
    println(localSubclassOfTopLevelBase())
    storedIteratorValue()
    genericNullableFields()
    nestedSingletonGenericReturn()
    nestedObjectReturnMatrix()
    dispatchInterfaceBodies()
    hashSetSuperConstructors()
}
