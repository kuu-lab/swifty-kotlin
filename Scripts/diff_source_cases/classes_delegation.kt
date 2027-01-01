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

fun main() {
    println(box())
    println(minimalLocalHierarchy())
    println(localCaptureWithoutInheritance())
    println(inheritedCaptureAcrossSeveralLevels())
    println(inheritedCaptureSurvivesShadowing())
    println(localSubclassOfTopLevelBase())
    storedIteratorValue()
    genericNullableFields()
}
