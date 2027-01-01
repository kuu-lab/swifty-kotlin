// DIFF_WASM
@Suppress("UNCHECKED_CAST")
fun asStringArray(value: Any): Array<String> = value as Array<String>

@Suppress("UNCHECKED_CAST")
fun stringArraySizeOrNull(value: Any): Int? = (value as? Array<String>)?.size

fun varargSize(vararg values: String): Int = asStringArray(values).size

private open class Parent
private class Child : Parent()
private class Peer
private enum class Marker { FIRST, SECOND }

@Suppress("UNCHECKED_CAST")
private fun arrayComponentCasts() {
    val ints: Any = arrayOf(1)
    val strings: Any = arrayOf("hey")
    val primitives: Any = intArrayOf(2, 3)
    val empty: Any = emptyArray<String>()
    val broad: Any = arrayOf<Any>("abc")
    val nullable: Any = arrayOfNulls<String>(1)
    val missing: Any? = null
    val nested: Any = arrayOf(arrayOf("a"))
    val children: Any = arrayOf(Child())
    val parents: Any = arrayOf(Parent())
    try {
        println(asStringArray(ints).size)
    } catch (e: ClassCastException) {
        println("ClassCastException")
    }
    println(stringArraySizeOrNull(ints))
    println((ints as? Array<Int>) != null)
    println((ints as? Array<Number>) != null)
    println((ints as? Array<out Number>) != null)
    println((ints as? Array<in String>) != null)
    println((ints as? Array<Any?>) != null)
    println((ints as? Array<*>) != null)
    println((strings as? Array<Int>) != null)
    println((strings as? Array<String>) != null)
    println((strings as? Array<CharSequence>) != null)
    println((primitives as? Array<Int>) != null)
    println((primitives as? Array<*>) != null)
    println((primitives as? IntArray) != null)
    println((empty as? Array<String>) != null)
    println((empty as? Array<Int>) != null)
    println((broad as? Array<String>) != null)
    println((nullable as? Array<Int>) != null)
    println((nullable as? Array<String?>) != null)
    println((nullable as? Array<String>) != null)
    println((missing as? Array<String>) != null)
    println((missing as Array<String>?) != null)
    println((nested as? Array<Array<Int>>) != null)
    println((nested as? Array<Array<String>>) != null)
    println((nested as? Array<Array<CharSequence>>) != null)
    println((nested as? Array<*>) != null)
    println((children as? Array<Parent>) != null)
    println((children as? Array<Peer>) != null)
    println((parents as? Array<Child>) != null)
    val list: Any = listOf("a").toTypedArray()
    println((list as? Array<String>) != null)
    println((list as? Array<Int>) != null)
    val copy: Any = arrayOf("a").copyOf()
    println((copy as? Array<String>) != null)
    println((copy as? Array<Int>) != null)
    val primitiveCopy: Any = intArrayOf(4, 5).copyOf()
    println((primitiveCopy as? IntArray)?.size)
    println((primitiveCopy as? Array<Int>) != null)
    val markers: Any = enumValues<Marker>()
    println((markers as? Array<Marker>)?.size)
    println((markers as? Array<String>) != null)
}

fun main() {
    println(varargSize("a", "b"))
    println(asStringArray(arrayOf("c")).size)
    println(asStringArray(listOf("d", "e", "f").toTypedArray()).size)

    println(stringArraySizeOrNull(arrayOf("g")))
    println(stringArraySizeOrNull(listOf("h")))

    try {
        ArrayList<Int>(-1)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    val list = ArrayList<Int>(4)
    list.add(1)
    println(list)

    try {
        throw RuntimeException("outer", IllegalStateException("inner"))
    } catch (e: RuntimeException) {
        println(e.message)
        println(e.cause?.message)
    }

    arrayComponentCasts()
}
