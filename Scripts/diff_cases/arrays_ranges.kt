import java.util.Objects
import java.util.Objects as JavaObjects
import kotlin.random.Random
import kotlin.random.nextULong
import kotlin.random.nextUInt
import kotlin.random.nextInt
import kotlin.random.nextLong
import java.util.Arrays

// KUU-1383: primitive-array getOrNull/elementAtOrElse/elementAt/single/singleOrNull/
// indexOfFirst/indexOfLast/toSet must resolve for every primitive array type.

private fun case_kuu1383_primitive_array_missing_extensions() {
    run {
        println("Int")
        val a = intArrayOf(3, 1, 2, 1)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { -1 })
        println(a.elementAtOrElse(9) { it })
        println(intArrayOf().elementAtOrElse(0) { -1 })
        println(intArrayOf(5).single())
        println(intArrayOf(5).singleOrNull())
        println(intArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2 })
        println(a.singleOrNull { it == 2 })
        println(a.singleOrNull { it > 5 })
        println(a.singleOrNull { it == 1 })
        println(a.indexOfFirst { it == 2 })
        println(a.indexOfFirst { it == 9 })
        println(a.indexOfLast { it == 1 })
        println(a.indexOfLast { it == 9 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { intArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Long")
        val a = longArrayOf(3L, 1L, 2L, 1L)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { -1L })
        println(a.elementAtOrElse(9) { it.toLong() })
        println(longArrayOf().elementAtOrElse(0) { -1L })
        println(longArrayOf(5L).single())
        println(longArrayOf(5L).singleOrNull())
        println(longArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2L })
        println(a.singleOrNull { it == 2L })
        println(a.singleOrNull { it > 5L })
        println(a.singleOrNull { it == 1L })
        println(a.indexOfFirst { it == 2L })
        println(a.indexOfFirst { it == 9L })
        println(a.indexOfLast { it == 1L })
        println(a.indexOfLast { it == 9L })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { longArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1L } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9L } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Byte")
        val a = byteArrayOf(3, 1, 2, 1)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { (-1).toByte() })
        println(a.elementAtOrElse(9) { it.toByte() })
        println(byteArrayOf().elementAtOrElse(0) { (-1).toByte() })
        println(byteArrayOf(5).single())
        println(byteArrayOf(5).singleOrNull())
        println(byteArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() > 5 })
        println(a.singleOrNull { it.toInt() == 1 })
        println(a.indexOfFirst { it.toInt() == 2 })
        println(a.indexOfFirst { it.toInt() == 9 })
        println(a.indexOfLast { it.toInt() == 1 })
        println(a.indexOfLast { it.toInt() == 9 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { byteArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it.toInt() == 1 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it.toInt() == 9 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Short")
        val a = shortArrayOf(3, 1, 2, 1)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { (-1).toShort() })
        println(a.elementAtOrElse(9) { it.toShort() })
        println(shortArrayOf().elementAtOrElse(0) { (-1).toShort() })
        println(shortArrayOf(5).single())
        println(shortArrayOf(5).singleOrNull())
        println(shortArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() > 5 })
        println(a.singleOrNull { it.toInt() == 1 })
        println(a.indexOfFirst { it.toInt() == 2 })
        println(a.indexOfFirst { it.toInt() == 9 })
        println(a.indexOfLast { it.toInt() == 1 })
        println(a.indexOfLast { it.toInt() == 9 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { shortArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it.toInt() == 1 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it.toInt() == 9 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Char")
        val a = charArrayOf('c', 'a', 'b', 'a')
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { 'z' })
        println(a.elementAtOrElse(9) { 'q' })
        println(charArrayOf().elementAtOrElse(0) { 'z' })
        println(charArrayOf('e').single())
        println(charArrayOf('e').singleOrNull())
        println(charArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 'b' })
        println(a.singleOrNull { it == 'b' })
        println(a.singleOrNull { it == 'z' })
        println(a.singleOrNull { it == 'a' })
        println(a.indexOfFirst { it == 'b' })
        println(a.indexOfFirst { it == 'z' })
        println(a.indexOfLast { it == 'a' })
        println(a.indexOfLast { it == 'z' })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { charArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 'a' } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 'z' } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Boolean")
        val a = booleanArrayOf(true, false)
        println(a.elementAt(1))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(1) { true })
        println(a.elementAtOrElse(9) { it > 0 })
        println(booleanArrayOf().elementAtOrElse(0) { false })
        println(booleanArrayOf(true).single())
        println(booleanArrayOf(true).singleOrNull())
        println(booleanArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { !it })
        println(a.singleOrNull { !it })
        println(a.singleOrNull { it && false })
        println(booleanArrayOf(true, true).singleOrNull { it })
        println(a.indexOfFirst { !it })
        println(a.indexOfFirst { it && false })
        println(a.indexOfLast { it })
        println(a.indexOfLast { it && false })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { booleanArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { booleanArrayOf(true, true).single { it } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it && false } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Float")
        val a = floatArrayOf(3f, 1f, 2f, 1f)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { -1f })
        println(a.elementAtOrElse(9) { it.toFloat() })
        println(floatArrayOf().elementAtOrElse(0) { -1f })
        println(floatArrayOf(5f).single())
        println(floatArrayOf(5f).singleOrNull())
        println(floatArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2f })
        println(a.singleOrNull { it == 2f })
        println(a.singleOrNull { it > 5f })
        println(a.singleOrNull { it == 1f })
        println(a.indexOfFirst { it == 2f })
        println(a.indexOfFirst { it == 9f })
        println(a.indexOfLast { it == 1f })
        println(a.indexOfLast { it == 9f })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { floatArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1f } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9f } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("Double")
        val a = doubleArrayOf(3.0, 1.0, 2.0, 1.0)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { -1.0 })
        println(a.elementAtOrElse(9) { it.toDouble() })
        println(doubleArrayOf().elementAtOrElse(0) { -1.0 })
        println(doubleArrayOf(5.0).single())
        println(doubleArrayOf(5.0).singleOrNull())
        println(doubleArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2.0 })
        println(a.singleOrNull { it == 2.0 })
        println(a.singleOrNull { it > 5.0 })
        println(a.singleOrNull { it == 1.0 })
        println(a.indexOfFirst { it == 2.0 })
        println(a.indexOfFirst { it == 9.0 })
        println(a.indexOfLast { it == 1.0 })
        println(a.indexOfLast { it == 9.0 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { doubleArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1.0 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9.0 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    unsignedBlocks()
}

@OptIn(ExperimentalUnsignedTypes::class)
fun unsignedBlocks() {
    run {
        println("UInt")
        val a = uintArrayOf(3u, 1u, 2u, 1u)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { 0u })
        println(a.elementAtOrElse(9) { it.toUInt() })
        println(uintArrayOf().elementAtOrElse(0) { 0u })
        println(uintArrayOf(5u).single())
        println(uintArrayOf(5u).singleOrNull())
        println(uintArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2u })
        println(a.singleOrNull { it == 2u })
        println(a.singleOrNull { it > 5u })
        println(a.singleOrNull { it == 1u })
        println(a.indexOfFirst { it == 2u })
        println(a.indexOfFirst { it == 9u })
        println(a.indexOfLast { it == 1u })
        println(a.indexOfLast { it == 9u })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { uintArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1u } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9u } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("ULong")
        val a = ulongArrayOf(3uL, 1uL, 2uL, 1uL)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { 0uL })
        println(a.elementAtOrElse(9) { it.toULong() })
        println(ulongArrayOf().elementAtOrElse(0) { 0uL })
        println(ulongArrayOf(5uL).single())
        println(ulongArrayOf(5uL).singleOrNull())
        println(ulongArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it == 2uL })
        println(a.singleOrNull { it == 2uL })
        println(a.singleOrNull { it > 5uL })
        println(a.singleOrNull { it == 1uL })
        println(a.indexOfFirst { it == 2uL })
        println(a.indexOfFirst { it == 9uL })
        println(a.indexOfLast { it == 1uL })
        println(a.indexOfLast { it == 9uL })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { ulongArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it == 1uL } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it == 9uL } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("UByte")
        val a = ubyteArrayOf(3u, 1u, 2u, 1u)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { 9u.toUByte() })
        println(a.elementAtOrElse(9) { it.toUByte() })
        println(ubyteArrayOf().elementAtOrElse(0) { 9u.toUByte() })
        println(ubyteArrayOf(5u).single())
        println(ubyteArrayOf(5u).singleOrNull())
        println(ubyteArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() > 5 })
        println(a.singleOrNull { it.toInt() == 1 })
        println(a.indexOfFirst { it.toInt() == 2 })
        println(a.indexOfFirst { it.toInt() == 9 })
        println(a.indexOfLast { it.toInt() == 1 })
        println(a.indexOfLast { it.toInt() == 9 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { ubyteArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it.toInt() == 1 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it.toInt() == 9 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
    run {
        println("UShort")
        val a = ushortArrayOf(3u, 1u, 2u, 1u)
        println(a.elementAt(2))
        println(a.getOrNull(1))
        println(a.getOrNull(9))
        println(a.getOrNull(-1))
        println(a.elementAtOrElse(2) { 9u.toUShort() })
        println(a.elementAtOrElse(9) { it.toUShort() })
        println(ushortArrayOf().elementAtOrElse(0) { 9u.toUShort() })
        println(ushortArrayOf(5u).single())
        println(ushortArrayOf(5u).singleOrNull())
        println(ushortArrayOf().singleOrNull())
        println(a.singleOrNull())
        println(a.single { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() == 2 })
        println(a.singleOrNull { it.toInt() > 5 })
        println(a.singleOrNull { it.toInt() == 1 })
        println(a.indexOfFirst { it.toInt() == 2 })
        println(a.indexOfFirst { it.toInt() == 9 })
        println(a.indexOfLast { it.toInt() == 1 })
        println(a.indexOfLast { it.toInt() == 9 })
        println(a.toSet())
        try { a.elementAt(9) } catch (e: ArrayIndexOutOfBoundsException) { println("elementAt-oob") }
        try { ushortArrayOf().single() } catch (e: NoSuchElementException) { println("NSEE:${e.message}") }
        try { a.single() } catch (e: IllegalArgumentException) { println("IAE:${e.message}") }
        try { a.single { it.toInt() == 1 } } catch (e: IllegalArgumentException) { println("IAE-p:${e.message}") }
        try { a.single { it.toInt() == 9 } } catch (e: NoSuchElementException) { println("NSEE-p:${e.message}") }
    }
}

// KUU-3600: a prefix increment with an omitted extension-operator argument
// must call the default-argument stub even when no postfix increment precedes it.
class A
operator fun A.inc(s: String = "OK"): A = this

var defaultCalls = 0
fun defaultStep(): Int {
    defaultCalls += 1
    return 2
}

fun verifyBooleanArray(values: BooleanArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyByteArray(values: ByteArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyShortArray(values: ShortArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyCharArray(values: CharArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyIntArray(values: IntArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1, 3))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1, 3))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 3)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyLongArray(values: LongArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyFloatArray(values: FloatArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

fun verifyDoubleArray(values: DoubleArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
fun verifyUByteArray(values: UByteArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
fun verifyUShortArray(values: UShortArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
fun verifyUIntArray(values: UIntArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
fun verifyULongArray(values: ULongArray) {
    check(values.scan("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.scanIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningFold("seed") { acc, _ -> acc } == listOf("seed", "seed", "seed"))
    check(values.runningFoldIndexed(0) { index, acc, _ -> acc + index } == listOf(0, 0, 1))
    check(values.runningReduce { acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.runningReduceIndexed { _, acc, _ -> acc } == listOf(values[0], values[0]))
    check(values.foldIndexed(0) { index, acc, _ -> acc + index } == 1)
    check(values.reduceIndexed { _, acc, _ -> acc } == values[0])
    check(values.reduceOrNull { acc, _ -> acc } == values[0])
    check(values.reduceIndexedOrNull { _, acc, _ -> acc } == values[0])
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
private fun caseArrayHOFCompleteness() {
    val booleans = booleanArrayOf(true, false)
    val bytes = byteArrayOf(1, 2)
    val shorts = shortArrayOf(1, 2)
    val chars = charArrayOf('a', 'b')
    val ints = intArrayOf(3, 1, 2)
    val longs = longArrayOf(1L, 2L)
    val floats = floatArrayOf(1f, 2f)
    val doubles = doubleArrayOf(1.0, 2.0)
    val ubytes = ubyteArrayOf(1u, 2u)
    val ushorts = ushortArrayOf(1u, 2u)
    val uints = uintArrayOf(1u, 2u)
    val ulongs = ulongArrayOf(1uL, 2uL)

    verifyBooleanArray(booleans)
    verifyByteArray(bytes)
    verifyShortArray(shorts)
    verifyCharArray(chars)
    verifyIntArray(ints)
    verifyLongArray(longs)
    verifyFloatArray(floats)
    verifyDoubleArray(doubles)
    verifyUByteArray(ubytes)
    verifyUShortArray(ushorts)
    verifyUIntArray(uints)
    verifyULongArray(ulongs)

    check(arrayOf("a").getOrNull(5) == null)
    check(arrayOf("a", "b", "a").indexOfLast { it == "a" } == 2)
    check(arrayOf(1, 2, 3).runningReduce { acc, value -> acc + value } == listOf(1, 3, 6))
    check(arrayOf(1, 2, 3).scanIndexed(0) { index, acc, value -> acc + index + value } == listOf(0, 1, 4, 9))
    check(arrayOf(1, 2, 3).runningFoldIndexed(0) { index, acc, value -> acc + index + value } == listOf(0, 1, 4, 9))
    check(arrayOf(1, 2, 3).runningReduceIndexed { index, acc, value -> acc + index + value } == listOf(1, 4, 9))
    check(arrayOf<Int>().runningReduce { acc, value -> acc + value }.isEmpty())
    check(ints.sortedByDescending { it } == listOf(3, 2, 1))
    check(intArrayOf(1, 2).scan(0) { acc, value -> acc + value } == listOf(0, 1, 3))
    check(intArrayOf(1, 2).runningFold(0) { acc, value -> acc + value } == listOf(0, 1, 3))
    check(intArrayOf(1, 2).runningReduce { acc, value -> acc + value } == listOf(1, 3))
    check(intArrayOf(1, 2).scanIndexed(0) { index, acc, value -> acc + index + value } == listOf(0, 1, 4))
    check(ints.scanIndexed(0) { index, acc, value -> acc + index + value } == listOf(0, 3, 5, 9))
    check(intArrayOf(1, 2).foldIndexed(0) { index, acc, value -> acc + index + value } == 4)
    check(intArrayOf(1, 2).reduceIndexed { index, acc, value -> acc + index + value } == 4)
    check(intArrayOf().reduceOrNull { acc, value -> acc + value } == null)
    check(intArrayOf().reduceIndexedOrNull { index, acc, value -> acc + index + value } == null)
    check(uintArrayOf(1u).max() == 1u)
    check(doubleArrayOf(1.0).zip(doubleArrayOf(2.0)) == listOf(1.0 to 2.0))

    check(ints.intersect(listOf(2, 4)) == setOf(2))
    check(ints.union(listOf(2, 4)) == setOf(1, 2, 3, 4))
    check(ints.subtract(listOf(1, 3)) == setOf(2))
    check(ints.takeWhile { it > 0 } == listOf(3, 1, 2))
    check(ints.dropWhile { it > 1 } == listOf(1, 2))
    check(ints.maxOf { it } == 3)
    check(ints.minByOrNull { it } == 1)
    check(arrayOf(1, 2, 3).minByOrNull { it } == 1)
    check(arrayOf(1, 2, 3).maxByOrNull { it } == 3)
    check(arrayOf(1, 2, 3).distinctBy { it % 2 } == listOf(1, 2))
    check(arrayOf(1, 2, 3).intersect(listOf(2, 4)) == setOf(2))
    check(arrayOf(1, 2, 3).union(listOf(2, 4)) == setOf(1, 2, 3, 4))
    check(arrayOf(1, 2, 3).subtract(listOf(1, 3)) == setOf(2))
    val joined = StringBuilder()
    ints.joinTo(joined) { "v$it" }
    check(joined.toString() == "v3, v1, v2")
    println("KUU-3448 array HOFs passed")
}

private fun caseSharedArrayFilterIsInstance() {
    val mixed: Array<Any?> = arrayOf("a", 1, null, "b", 2L, true)
    println(mixed.filterIsInstance<String>())
    println(mixed.filterIsInstance<Int>())
    println(mixed.filterIsInstance<String?>())
    println(mixed.filterIsInstance<Number>())
    println(emptyArray<Any>().filterIsInstance<String>())

    val observed = mutableListOf<String?>()
    println(objectArrayFilterNonlocal(observed))
    println(observed)
    val live: Array<String?> = arrayOf("first", null, "tail")
    val selected: List<String?> = live.filter { value ->
        if (value == "first") live[2] = "changed"
        value != null
    }
    println(selected)
    val throwSeen = mutableListOf<String?>()
    try {
        arrayOf<String?>("before", null, "after").filter { value ->
            throwSeen.add(value)
            if (value == null) throw IllegalStateException("filter-stop")
            true
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(throwSeen)
    println(emptyArray<String?>().filter { error("empty callback") })
}

private fun objectArrayFilterNonlocal(seen: MutableList<String?>): String {
    val source: Array<String?> = arrayOf("accepted", null, "unreachable")
    source.filter { value ->
        seen.add(value)
        if (value == null) return "array-filter-nonlocal"
        true
    }
    return "missed"
}

private class ArrayBulkDestination(
    private val source: Array<Int?>,
    private val reject: Boolean,
    private val failAfterFirst: Boolean
) : AbstractMutableCollection<Int?>() {
    val observed = mutableListOf<Int?>()
    private val stored = mutableListOf<Int?>()
    var bulkCalls = 0
    override val size: Int get() = stored.size
    override fun iterator(): MutableIterator<Int?> = stored.iterator()
    override fun add(element: Int?): Boolean {
        observed.add(element)
        if (reject) return false
        stored.add(element)
        return true
    }
    override fun addAll(elements: Collection<Int?>): Boolean {
        bulkCalls += 1
        if (source.isNotEmpty()) source[0] = 91
        var changed = false
        var index = 0
        for (element in elements) {
            if (add(element)) changed = true
            if (index == 0 && source.size > 1) source[source.size - 1] = null
            if (index == 0 && failAfterFirst) throw IllegalStateException("bulk failure")
            index += 1
        }
        return changed
    }
}

private fun caseArrayAddAllLiveBulkView() {
    for (length in listOf(0, 1, 3, 4)) {
        for (reject in listOf(false, true)) {
            for (failAfterFirst in listOf(false, true)) {
                val source = Array<Int?>(length) { if (it % 2 == 0) 7 else null }
                val destination = ArrayBulkDestination(source, reject, failAfterFirst)
                val receiver: MutableCollection<Int?> = destination
                try {
                    println(receiver.addAll(source))
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(destination.bulkCalls)
                println(destination.observed)
                println(destination.toList())
                println(source.contentToString())
            }
        }
    }
}

private fun caseArrayRequireNoNulls() {
    val nullable: Array<Int?> = arrayOf(1, 2)
    val nonNull: Array<Int> = nullable.requireNoNulls()
    println(nonNull.contentToString())

    try {
        arrayOf<Int?>(1, null).requireNoNulls()
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("null rejected")
    }
}

class Counter(val value: Int)
operator fun Counter.inc(step: Int = defaultStep()): Counter = Counter(value + step)
operator fun Counter.dec(step: Int = defaultStep()): Counter = Counter(value - step)

private fun caseExtensionPrefixIncDefaultArgument() {
    var a = A()
    ++a
    println("OK")

    var counter = Counter(10)
    ++counter
    println("prefix statement: ${counter.value}, defaults=$defaultCalls")
    val prefix = ++counter
    println("prefix value: ${prefix.value}, current=${counter.value}, defaults=$defaultCalls")
    val postfix = counter++
    println("postfix value: ${postfix.value}, current=${counter.value}, defaults=$defaultCalls")
    val decrement = --counter
    println("prefix decrement: ${decrement.value}, current=${counter.value}, defaults=$defaultCalls")
    val postDecrement = counter--
    println("postfix decrement: ${postDecrement.value}, current=${counter.value}, defaults=$defaultCalls")
}

// Regression: prefix increment/decrement results must retain their unsigned
// value and runtime type when returned through Any?.
private var byteProperty: UByte = 0u
private var shortProperty: UShort = 0u
private var intProperty: UInt = 0u
private var longProperty: ULong = 0uL

fun prefixDecrementUByteLocal(): Any? {
    var value: UByte = 0u
    return --value
}

fun prefixIncrementUByteLocal(): Any? {
    var value: UByte = 255u
    return ++value
}

fun prefixDecrementUShortLocal(): Any? {
    var value: UShort = 0u
    return --value
}

fun prefixIncrementUShortLocal(): Any? {
    var value: UShort = 65535u
    return ++value
}

fun prefixDecrementUIntLocal(): Any? {
    var value: UInt = 0u
    return --value
}

fun prefixIncrementUIntLocal(): Any? {
    var value: UInt = 4294967295u
    return ++value
}

fun prefixDecrementULongLocal(): Any? {
    var value: ULong = 0uL
    return --value
}

fun prefixIncrementULongLocal(): Any? {
    var value: ULong = 18446744073709551615uL
    return ++value
}

fun prefixDecrementUByteProperty(): Any? {
    byteProperty = 0u
    return --byteProperty
}

fun prefixIncrementUByteProperty(): Any? {
    byteProperty = 0u
    return ++byteProperty
}

fun prefixDecrementUShortProperty(): Any? {
    shortProperty = 0u
    return --shortProperty
}

fun prefixIncrementUShortProperty(): Any? {
    shortProperty = 0u
    return ++shortProperty
}

fun prefixDecrementUIntProperty(): Any? {
    intProperty = 0u
    return --intProperty
}

fun prefixIncrementUIntProperty(): Any? {
    intProperty = 0u
    return ++intProperty
}

fun prefixDecrementULongProperty(): Any? {
    longProperty = 0uL
    return --longProperty
}

fun prefixIncrementULongProperty(): Any? {
    longProperty = 0uL
    return ++longProperty
}

private fun matches(value: Any?, expectedValue: String, expectedType: String): Boolean {
    if (value == null) return false
    return value.toString() == expectedValue && value::class.simpleName == expectedType
}

fun unsignedPrefixBox(): String {
    if (!matches(prefixDecrementUByteLocal(), "255", "UByte")) return "FAIL UByte --"
    if (!matches(prefixIncrementUByteLocal(), "0", "UByte")) return "FAIL UByte ++"
    if (!matches(prefixDecrementUShortLocal(), "65535", "UShort")) return "FAIL UShort --"
    if (!matches(prefixIncrementUShortLocal(), "0", "UShort")) return "FAIL UShort ++"
    if (!matches(prefixDecrementUIntLocal(), "4294967295", "UInt")) return "FAIL UInt --"
    if (!matches(prefixIncrementUIntLocal(), "0", "UInt")) return "FAIL UInt ++"
    if (!matches(prefixDecrementULongLocal(), "18446744073709551615", "ULong")) return "FAIL ULong --"
    if (!matches(prefixIncrementULongLocal(), "0", "ULong")) return "FAIL ULong ++"
    if (!matches(prefixDecrementUByteProperty(), "255", "UByte")) return "FAIL UByte property --"
    if (!matches(prefixIncrementUByteProperty(), "1", "UByte")) return "FAIL UByte property ++"
    if (!matches(prefixDecrementUShortProperty(), "65535", "UShort")) return "FAIL UShort property --"
    if (!matches(prefixIncrementUShortProperty(), "1", "UShort")) return "FAIL UShort property ++"
    if (!matches(prefixDecrementUIntProperty(), "4294967295", "UInt")) return "FAIL UInt property --"
    if (!matches(prefixIncrementUIntProperty(), "1", "UInt")) return "FAIL UInt property ++"
    if (!matches(prefixDecrementULongProperty(), "18446744073709551615", "ULong")) return "FAIL ULong property --"
    if (!matches(prefixIncrementULongProperty(), "1", "ULong")) return "FAIL ULong property ++"
    return "OK"
}

private fun caseUnsignedPrefixIncrementDecrementBoxing() {
    println(unsignedPrefixBox())
}

// Regression (KUU-3790): `var a: ULong = 0u` keeps the `.uintLiteral` expr kind
// while the bound type is ULong. Boxing reads of that slot to `Any`/`Any?` must
// use the ULong narrowULongBox, not `kk_box_uint` — prefix/postfix inc/dec results and
// plain reads alike — or values above UInt32 truncate to 32 bits.
fun narrowPrefixDecrementULongLocal(): Any? {
    var value: ULong = 0u
    return --value
}

fun narrowPrefixIncrementULongLocal(): Any? {
    var value: ULong = 0u
    ++value
    --value
    return --value
}

fun narrowPostfixDecrementULongLocal(): Any? {
    var value: ULong = 0u
    value--
    return value--
}

fun narrowPostfixIncrementULongLocal(): Any? {
    var value: ULong = 0u
    value++
    return value++
}

fun readAfterULongWrite(): Any? {
    var value: ULong = 0u
    value = 18446744073709551615uL
    return value
}

fun boxedIsCheckULong(): Boolean {
    var value: ULong = 0u
    val boxed: Any? = --value
    return boxed is ULong && boxed !is UInt
}

private fun matchesNarrowULong(value: Any?, expectedValue: String, expectedType: String): Boolean {
    if (value == null) return false
    return value.toString() == expectedValue && value::class.simpleName == expectedType
}

fun narrowULongBox(): String {
    if (!matchesNarrowULong(narrowPrefixDecrementULongLocal(), "18446744073709551615", "ULong")) return "FAIL ULong local --"
    if (!matchesNarrowULong(narrowPrefixIncrementULongLocal(), "18446744073709551615", "ULong")) return "FAIL ULong local ++"
    if (!matchesNarrowULong(narrowPostfixDecrementULongLocal(), "18446744073709551615", "ULong")) return "FAIL ULong postfix --"
    if (!matchesNarrowULong(narrowPostfixIncrementULongLocal(), "1", "ULong")) return "FAIL ULong postfix ++"
    if (!matchesNarrowULong(readAfterULongWrite(), "18446744073709551615", "ULong")) return "FAIL ULong read"
    if (!boxedIsCheckULong()) return "FAIL ULong is-check"
    var a: ULong = 0u
    val r: Any? = --a
    if (!matchesNarrowULong(r, "18446744073709551615", "ULong")) return "FAIL ULong val Any? --"
    val rr: Any = r as Any
    if (!matchesNarrowULong(rr, "18446744073709551615", "ULong")) return "FAIL ULong Any --"
    val v: ULong = 0u
    val vv: Any? = v
    if (!matchesNarrowULong(vv, "0", "ULong")) return "FAIL ULong val direct narrowULongBox"
    return "OK"
}

private fun caseULongNarrowLiteralIncDecBoxing() {
    println(narrowULongBox())
}

fun caseKsp1285IntRangeCrossContains() {
    val ordinary = -2..2
    println(ordinary.contains((-2).toByte()))
    println((-3).toByte() in ordinary)
    println(ordinary.contains((-2).toShort()))
    println(3.toShort() in ordinary)
    println(ordinary.contains(-2L))
    println(3L in ordinary)

    val full = Int.MIN_VALUE..Int.MAX_VALUE
    println(full.contains(Byte.MIN_VALUE))
    println(Byte.MAX_VALUE in full)
    println(full.contains(Short.MIN_VALUE))
    println(Short.MAX_VALUE in full)
    println(full.contains(Int.MIN_VALUE.toLong()))
    println(Int.MAX_VALUE.toLong() in full)
    println(full.contains(Int.MIN_VALUE.toLong() - 1L))
    println((Int.MAX_VALUE.toLong() + 1L) in full)

    val empty = 3..2
    println(empty.contains(Byte.MIN_VALUE))
    println(Byte.MAX_VALUE in empty)
    println(empty.contains(Short.MIN_VALUE))
    println(Short.MAX_VALUE in empty)
    println(empty.contains(Int.MIN_VALUE.toLong() - 1L))
    println((Int.MAX_VALUE.toLong() + 1L) in empty)
}

private fun caseIntRangeStepReturnsProgression() {
    val erasedRange: Any = 1..3
    val equalRange: Any = 1..3
    val emptyRange: Any = 3..1
    val otherEmptyRange: Any = 0 until Int.MIN_VALUE
    println(erasedRange == equalRange)
    println(erasedRange.equals(equalRange))
    println(erasedRange == (1..4))
    println(emptyRange == otherEmptyRange)
    println(emptyRange == erasedRange)
    println(erasedRange == ((1..3) step 1))
    println(erasedRange == (1L..3L))
    println(erasedRange.hashCode())
    println(equalRange.hashCode())
    println(emptyRange.hashCode())
    println(otherEmptyRange.hashCode())
    val bigRange: Any = (Int.MAX_VALUE - 1)..Int.MAX_VALUE
    println(bigRange.hashCode())
    println(listOf(erasedRange).contains(equalRange))
    println((1..10).step(3))
    println((1..10) step 3)
    println((1..3).step(2))
    println((1..10).step(4).toString())
    println((1..3).step(1))
    val range: IntRange = 1..10
    val progression = range.step(3)
    println(progression)
    println(progression.step)
    println(progression.toList())
    val erased: Any = progression
    println(erased)
    println(erased is IntProgression)
    println(erased is IntRange)
    println((1..10).step(3).step(2))
    println((10 downTo 1).step(3))
    println((5..3).step(2))
    println((1L..10L).step(3))
    println(('a'..'z').step(3))
    println((1u..10u).step(3))
    println((1uL..10uL).step(3))
}

private fun caseUIntRangeMembershipAndAggregates() {
    val empty: UIntRange = 5u..1u
    println(empty.isEmpty())
    println(empty.firstOrNull())
    println(empty.lastOrNull())
    println(empty.sum())
    println(empty.count())
    println(empty.toList())
    println(empty.contains(3u))

    val range: UIntRange = 1u..5u
    println(range.isEmpty())
    println(range.first)
    println(range.last)
    println(range.firstOrNull())
    println(range.lastOrNull())
    println(range.count())
    println(range.sum())
    println(range.toList())
    println(range.contains(3u))
    println(range.contains(10u))
    println(range.reversed().toList())
    println(range.sorted())
    println((5u downTo 1u).sorted())

    val maxR: UIntRange = (UInt.MAX_VALUE - 2u)..UInt.MAX_VALUE
    println(maxR.count())
    println(maxR.last)
    println(maxR.contains(UInt.MAX_VALUE))
    println(maxR.sum())
    println(maxR.toList())
}

private fun UIntRange.contains(scopedMarker: UInt): Boolean = scopedMarker == 7u

private fun caseUIntRangeScopedMembership() {
    val range: UIntRange = 1u..4u
    val marker: UInt = 7u
    val missing: UIntRange? = null
    println("[uint_range_scoped_membership] ${range.contains(scopedMarker = marker)}/" +
        "${(1u..4u).contains(scopedMarker = 7u)}/${range.contains(value = 7u)}/" +
        "${missing?.contains(scopedMarker = marker)}")
}

private fun caseScopedCrossWidthMembership() {
    operator fun IntRange.contains(value: Byte): Boolean = value.toInt() == 7
    val positive: Byte = 7
    val negative: Byte = 3
    val rx = 1..4
    println("[range_scoped_cross_width_operator] ${positive in rx}/${negative in rx}")
}

private fun caseScopedWideRangeAndProgressionOperators() {
    operator fun ULongRange.contains(value: UInt): Boolean = value == 7u
    operator fun LongRange.contains(value: Short): Boolean = value == 7.toShort()
    operator fun IntProgression.contains(value: Int): Boolean = value == 7
    val signed = 1L..4L
    val unsigned = 1uL..4uL
    val progression: IntProgression = 1..9 step 2
    val positive: Short = 7
    val negative: Short = 2
    val upositive: UInt = 7u
    val unegative: UInt = 2u
    println("[range_scoped_signed_operator] ${positive in signed}/${negative !in signed}/${2 in signed}")
    println("[range_scoped_unsigned_operator] ${upositive in unsigned}/${unegative !in unsigned}/${2u in unsigned}")
    println("[progression_scoped_operator] ${7 in progression}/${3 !in progression}")
}

private fun caseUnsignedComparisonHighBitSetULong() {
    val small: ULong = 5uL
    val big: ULong = 17663719463477156090uL
    println(small >= 0uL)
    println(big >= 0uL)
    println(big > small)
    println(big >= small)
    println(small < big)
    println(small <= big)
    println(big < small)
    println(big <= small)
}

private fun caseUnsignedComparisonULongMaxValueBoundary() {
    println(ULong.MAX_VALUE >= 0uL)
    println(ULong.MAX_VALUE > 0uL)
    println(0uL < ULong.MAX_VALUE)
    println(ULong.MAX_VALUE >= ULong.MAX_VALUE)
    println(ULong.MAX_VALUE <= ULong.MAX_VALUE)
}

private fun caseUnsignedComparisonAndToStringUIntUnaffected() {
    val small: UInt = 5u
    val big: UInt = UInt.MAX_VALUE
    println(small >= 0u)
    println(big >= 0u)
    println(big > small)
    println(big.toString())
}

private class UnsignedArrayNullableExtremaKey(val label: String, val comparisons: StringBuilder) : Comparable<UnsignedArrayNullableExtremaKey> {
    override fun compareTo(other: UnsignedArrayNullableExtremaKey): Int {
        comparisons.append(label).append(":").append(other.label).append(";")
        return 0
    }
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayNullableExtremaNonlocal(values: UIntArray): String {
    values.maxOfOrNull { if (it > 5u) return "exit:$it"; it }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayNullableSelectorExtrema() {
    val ubyteValues = ubyteArrayOf(255u, 0u, 255u)
    val ubyteEmpty = ubyteArrayOf()
    println(ubyteValues.minOfOrNull(selector = { it }))
    println(ubyteEmpty.minOfOrNull { it })
    val ubyteminOfOrNullFloat: Float? = ubyteValues.minOfOrNull { it.toFloat() }
    println(ubyteminOfOrNullFloat?.toRawBits())
    println(ubyteEmpty.minOfOrNull { it.toFloat() })
    val ubyteminOfOrNullDouble: Double? = ubyteValues.minOfOrNull { it.toDouble() }
    println(ubyteminOfOrNullDouble?.toRawBits())
    println(ubyteEmpty.minOfOrNull { it.toDouble() })
    println(ubyteValues.maxOfOrNull(selector = { it }))
    println(ubyteEmpty.maxOfOrNull { it })
    val ubytemaxOfOrNullFloat: Float? = ubyteValues.maxOfOrNull { it.toFloat() }
    println(ubytemaxOfOrNullFloat?.toRawBits())
    println(ubyteEmpty.maxOfOrNull { it.toFloat() })
    val ubytemaxOfOrNullDouble: Double? = ubyteValues.maxOfOrNull { it.toDouble() }
    println(ubytemaxOfOrNullDouble?.toRawBits())
    println(ubyteEmpty.maxOfOrNull { it.toDouble() })
    val ushortValues = ushortArrayOf(65535u, 0u, 65535u)
    val ushortEmpty = ushortArrayOf()
    println(ushortValues.minOfOrNull(selector = { it }))
    println(ushortEmpty.minOfOrNull { it })
    val ushortminOfOrNullFloat: Float? = ushortValues.minOfOrNull { it.toFloat() }
    println(ushortminOfOrNullFloat?.toRawBits())
    println(ushortEmpty.minOfOrNull { it.toFloat() })
    val ushortminOfOrNullDouble: Double? = ushortValues.minOfOrNull { it.toDouble() }
    println(ushortminOfOrNullDouble?.toRawBits())
    println(ushortEmpty.minOfOrNull { it.toDouble() })
    println(ushortValues.maxOfOrNull(selector = { it }))
    println(ushortEmpty.maxOfOrNull { it })
    val ushortmaxOfOrNullFloat: Float? = ushortValues.maxOfOrNull { it.toFloat() }
    println(ushortmaxOfOrNullFloat?.toRawBits())
    println(ushortEmpty.maxOfOrNull { it.toFloat() })
    val ushortmaxOfOrNullDouble: Double? = ushortValues.maxOfOrNull { it.toDouble() }
    println(ushortmaxOfOrNullDouble?.toRawBits())
    println(ushortEmpty.maxOfOrNull { it.toDouble() })
    val uintValues = uintArrayOf(UInt.MAX_VALUE, 0u, UInt.MAX_VALUE)
    val uintEmpty = uintArrayOf()
    println(uintValues.minOfOrNull(selector = { it }))
    println(uintEmpty.minOfOrNull { it })
    val uintminOfOrNullFloat: Float? = uintValues.minOfOrNull { it.toFloat() }
    println(uintminOfOrNullFloat?.toRawBits())
    println(uintEmpty.minOfOrNull { it.toFloat() })
    val uintminOfOrNullDouble: Double? = uintValues.minOfOrNull { it.toDouble() }
    println(uintminOfOrNullDouble?.toRawBits())
    println(uintEmpty.minOfOrNull { it.toDouble() })
    println(uintValues.maxOfOrNull(selector = { it }))
    println(uintEmpty.maxOfOrNull { it })
    val uintmaxOfOrNullFloat: Float? = uintValues.maxOfOrNull { it.toFloat() }
    println(uintmaxOfOrNullFloat?.toRawBits())
    println(uintEmpty.maxOfOrNull { it.toFloat() })
    val uintmaxOfOrNullDouble: Double? = uintValues.maxOfOrNull { it.toDouble() }
    println(uintmaxOfOrNullDouble?.toRawBits())
    println(uintEmpty.maxOfOrNull { it.toDouble() })
    val ulongValues = ulongArrayOf(ULong.MAX_VALUE, 0uL, ULong.MAX_VALUE)
    val ulongEmpty = ulongArrayOf()
    println(ulongValues.minOfOrNull(selector = { it }))
    println(ulongEmpty.minOfOrNull { it })
    val ulongminOfOrNullFloat: Float? = ulongValues.minOfOrNull { it.toFloat() }
    println(ulongminOfOrNullFloat?.toRawBits())
    println(ulongEmpty.minOfOrNull { it.toFloat() })
    val ulongminOfOrNullDouble: Double? = ulongValues.minOfOrNull { it.toDouble() }
    println(ulongminOfOrNullDouble?.toRawBits())
    println(ulongEmpty.minOfOrNull { it.toDouble() })
    println(ulongValues.maxOfOrNull(selector = { it }))
    println(ulongEmpty.maxOfOrNull { it })
    val ulongmaxOfOrNullFloat: Float? = ulongValues.maxOfOrNull { it.toFloat() }
    println(ulongmaxOfOrNullFloat?.toRawBits())
    println(ulongEmpty.maxOfOrNull { it.toFloat() })
    val ulongmaxOfOrNullDouble: Double? = ulongValues.maxOfOrNull { it.toDouble() }
    println(ulongmaxOfOrNullDouble?.toRawBits())
    println(ulongEmpty.maxOfOrNull { it.toDouble() })
    val comparisons = StringBuilder()
    val values = uintArrayOf(2u, 3u, 4u)
    println(values.minOfOrNull { UnsignedArrayNullableExtremaKey(it.toString(), comparisons) }?.label)
    println(values.maxOfOrNull { UnsignedArrayNullableExtremaKey(it.toString(), comparisons) }?.label)
    println(comparisons)
    val nanD: Double? = values.maxOfOrNull { if (it == 3u) Double.NaN else it.toDouble() }
    val nanF: Float? = values.minOfOrNull { if (it == 2u) Float.NaN else it.toFloat() }
    println(nanD?.isNaN())
    println(nanF?.isNaN())
    val minZeroD: Double? = values.minOfOrNull { if (it == 3u) -0.0 else 0.0 }
    val maxZeroF: Float? = values.maxOfOrNull { if (it == 3u) 0.0f else -0.0f }
    println(1.0 / minZeroD!!)
    println(1.0f / maxZeroF!!)
    var visited = 0
    println(ulongArrayOf(42uL).maxOfOrNull { visited++; it.toString() })
    println(visited)
    println(uintArrayOf().minOfOrNull { visited++; it })
    println(visited)
    try { values.maxOfOrNull { if (it == 3u) throw IllegalArgumentException("callback"); it } } catch (e: IllegalArgumentException) { println(e.message) }
    println(unsignedArrayNullableExtremaNonlocal(uintArrayOf(0u, 6u, 7u)))
}

fun caseKsp1290UIntRangeCrossContains() {
    val ordinary = 4u..8u
    println(ordinary.contains(4.toUByte()))
    println(9.toUByte() in ordinary)
    println(ordinary.contains(8.toUShort()))
    println(3.toUShort() in ordinary)
    println(ordinary.contains(4uL))
    println(9uL in ordinary)

    val full = 0u..UInt.MAX_VALUE
    println(full.contains(UByte.MIN_VALUE))
    println(UByte.MAX_VALUE in full)
    println(full.contains(UShort.MAX_VALUE))
    println(UShort.MAX_VALUE in full)
    println(full.contains(UInt.MAX_VALUE.toULong()))
    println(UInt.MAX_VALUE.toULong() in full)
    println(full.contains(4294967296uL))
    println(4294967296uL in full)

    val empty = 5u..4u
    println(empty.contains(5.toUByte()))
    println(5uL in empty)
    println(empty.contains(5.toUShort()))
}

private fun caseUnsignedRangeMembershipOperator() {
    println(3u in (1u..5u))
    println(7u in (1u..5u))
    println(7u !in (1u..5u))
    println(3uL in (1uL..5uL))
    println(7uL in (1uL..5uL))
    println(7uL !in (1uL..5uL))
    println(3 in (1..5))
    println(7 !in (1..5))
    println('c' in ('a'..'e'))
    println('z' in ('a'..'e'))
}

private fun ClosedFloatingPointRange<Double>.start(): String = "extension:" + start
private fun ClosedFloatingPointRange<Float>.endInclusive(): String = "extension:" + endInclusive

private fun caseFloatingPointRangeMembershipAndStringification() {
    // KUU-748 regression: a range literal used directly as the
    // `in` receiver must keep its floating-point element type.
    println(0.5 in 0.0..1.0)
    println(0.0 in 0.0..1.0)
    println(1.0 in 0.0..1.0)
    println(1.5 in 0.0..1.0)
    println(0.5f in 0.0f..1.0f)
    println(1.5 in 1.0..2.0)

    val doubleClosed = 1.0..10.50
    println(doubleClosed.start)
    println(doubleClosed.endInclusive)
    println(10.50 in doubleClosed)
    println(doubleClosed.contains(10.50))
    println(doubleClosed.isEmpty())
    println(doubleClosed.toString())
    println(doubleClosed)
    println(0.5 !in doubleClosed)
    println((1.0..Double.NaN).isEmpty())

    val floatClosed = 1.0f..10.50f
    println(floatClosed.start)
    println(floatClosed.endInclusive)
    println(10.50f in floatClosed)
    println(floatClosed.contains(10.50f))
    println(floatClosed.isEmpty())
    println(floatClosed.toString())
    println(floatClosed)
    println(0.5f !in floatClosed)
    println((1.0f..Float.NaN).isEmpty())

    val doubleOpen = 1.0..<10.50
    println(10.0 in doubleOpen)
    println(5.0f in doubleOpen)
    println(doubleOpen.contains(5.0f))
    println(10.50 in doubleOpen)
    println(doubleOpen.contains(10.50))
    println(doubleOpen.isEmpty())
    println(doubleOpen.toString())
    println(doubleOpen)

    val floatOpen = 1.0f..<10.50f
    println(10.0f in floatOpen)
    println(10.50f in floatOpen)
    println(floatOpen.contains(10.50f))
    println(floatOpen.isEmpty())
    println(floatOpen.toString())
    println(floatOpen)
}

private fun inheritedWideIterator(): Iterator<Long> = object : LateSourceWideIterator() {
    var available = true
    override fun hasNext(): Boolean = available
    override fun read(): Long { available = false; return Long.MIN_VALUE }
}
private fun importedWideIterator(a: LongArray): Iterator<Long> = object : LongIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < a.size
    override fun nextLong(): Long = a[index++]
}
private fun inheritedNullableIterator(): Iterator<Long?> = object : LateSourceNullableIterator() {
    private var index = 0
    override fun hasNext(): Boolean = index < 3
    override fun read(): Long? = when (index++) { 0 -> null; 1 -> Long.MIN_VALUE; else -> 35L }
}
private fun inheritedIntIterator(): Iterator<Int> = object : LateSourceIntIterator() {
    var available = true
    override fun hasNext(): Boolean = available
    override fun read(): Int { available = false; return 17 }
}
private abstract class LateSourceWideIterator : Iterator<Long> {
    final override fun next(): Long = read()
    abstract fun read(): Long
}
private abstract class LateSourceNullableIterator : Iterator<Long?> {
    final override fun next(): Long? = read()
    abstract fun read(): Long?
}
private abstract class LateSourceIntIterator : Iterator<Int> {
    final override fun next(): Int = read()
    abstract fun read(): Int
}
private fun caseInheritedIteratorErasure() {
    val raw = longArrayOf(Long.MIN_VALUE, 42L)
    println(Sequence { inheritedWideIterator() }.toList().joinToString())
    println(Sequence { importedWideIterator(raw) }.toList().joinToString())
    println(Sequence { inheritedNullableIterator() }.toList().joinToString())
    println(Sequence { inheritedIntIterator() }.toList().joinToString())
    println(inheritedWideIterator().next())
}

private fun caseForInRangePrintSequence() {
    for (i in 1..4) {
        print(i)
    }
    println()
}

// KUU-3993: range/progression forEach must allow returns from the enclosing function.
fun rangeBareReturn() {
    (1..3).forEach {
        println("range:$it")
        if (it == 2) return
    }
    println("range:after")
}

fun listBareReturn() {
    listOf(1).forEach {
        println("list:$it")
        if (it == 1) return
    }
    println("list:after")
}

fun rangeValueReturn(range: IntRange): Int {
    range.forEach { if (it == 2) return it }
    return -1
}

fun progressionValueReturn(progression: IntProgression): Int {
    var visited = 0
    progression.forEach {
        visited++
        if (visited == 2) return it
    }
    return -1
}

fun nestedReturn(): Int {
    (1..3).forEach { outer ->
        (3 downTo 1 step 2).forEach { inner ->
            if (outer == 2 && inner == 1) return outer * 10 + inner
        }
    }
    return -1
}

fun labeledReturn(): Int {
    var sum = 0
    (1..3).forEach {
        if (it == 2) return@forEach
        sum += it
    }
    return sum
}

fun returnWithFinally(): Int {
    try {
        (1..3).forEach { if (it == 2) return it }
    } finally {
        println("finally")
    }
    return -1
}

fun caseKuu3993IntRangeForEachNonLocalReturn() {
    rangeBareReturn()
    listBareReturn()
    println(rangeValueReturn(1..3))
    println(rangeValueReturn(3..1))
    println(progressionValueReturn(1..5 step 2))
    println(progressionValueReturn(5 downTo 1 step 2))
    println(progressionValueReturn(3..1 step 2))
    println(nestedReturn())
    println(labeledReturn())
    println(returnWithFinally())
}

private fun case_range_int_map_indexed() {
    println((1..4).mapIndexed { index, value -> index + value })
    println((1..1).mapIndexed { index, value -> index + value })
    println((1..0).mapIndexed { index, value -> index + value })
}

private fun case_range_int_map_not_null() {
    println((1..5).mapNotNull { if (it % 2 == 0) null else it })
    println((2..2).mapNotNull { if (it % 2 == 0) null else it })
    println((1..0).mapNotNull { if (it % 2 == 0) null else it })
}

private fun case_range_int_filter_indexed() {
    println((1..4).filterIndexed { index, _ -> index % 2 == 0 })
    println((10..13).filterIndexed { index, value -> index == 0 || value > 11 })
    println((1..0).filterIndexed { index, _ -> index % 2 == 0 })
}

private fun case_range_int_find_last() {
    println((1..6).findLast { it % 2 == 0 })
    println((1..5).findLast { it > 10 })
    println((1..0).findLast { it % 2 == 0 })
    println((3..3).findLast { it == 3 })
}

private fun case_range_int_reduce_indexed() {
    println((1..4).reduceIndexed { index, acc, value -> acc + index + value })
    println((5..5).reduceIndexed { index, acc, value -> acc + index + value })
}

private fun case_range_int_reduce() {
    println((1..4).reduce { acc, v -> acc + v })
}

private fun case_range_int_declining_map_indexed() {
    println((5 downTo 3).mapIndexed { index, value -> index + value })
}

private fun case_range_long_min_erased_iteration() {
    val boundary = Long.MIN_VALUE + 1L downTo Long.MIN_VALUE
    println(boundary.toList())
    println(boundary.filter { true })
    println(boundary.find { true })
}

fun caseArrayMutationAndRange(): String {
    val init: (Int) -> Int = { it + 10 }
    var n = 3
    val boxed = Array<Int>(n, if (n == 3) { n = 1; init } else init)
    println("array_size_snapshot=${boxed.size}:${boxed.contentToString()}:$n")
    n = 3
    val primitive = IntArray(n, if (n == 3) { n = 1; init } else init)
    println("primitive_size_snapshot=${primitive.size}:${primitive.contentToString()}:$n")
    n = 3
    val reversed = Array<Int>(init = if (n == 3) { n = 1; init } else init, size = n)
    println("array_named_order=${reversed.size}:${reversed.contentToString()}:$n")
    n = 3
    val stable = Array<Int>(n, init)
    println("array_size_control=${stable.size}:${stable.contentToString()}:$n")
    val values = IntArray(5) { it + 1 }
    for (index in 1..3) {
        values[index] *= index
    }
    return values[3].toString()
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedChecks() {
    val uInts = uintArrayOf(4u, 8u, 15u)
    println(uInts.toList().contains(uInts.random()))
    println(uInts.toList().contains(uInts.random(Random(42))))
    println(uInts.randomOrNull() != null)
    println(uInts.toList().contains(uInts.randomOrNull(Random(7)) ?: 0u))
    println(uintArrayOf().randomOrNull() == null)
    println(ulongArrayOf(7uL).random() == 7uL)
    println(ubyteArrayOf(9u).randomOrNull(Random(3)) == 9u.toUByte())
    println(ushortArrayOf(11u).random() == 11u.toUShort())
    try {
        ubyteArrayOf().random(Random(1))
        println(false)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayLastIndexOf() {
    val bytes: Int = ubyteArrayOf(255u, 3u, 255u).lastIndexOf(element = 255u)
    val shorts: Int = ushortArrayOf(255u, 65535u, 255u).lastIndexOf(65535u)
    val ints: Int = uintArrayOf(UInt.MAX_VALUE, 65535u, UInt.MAX_VALUE, 65535u).lastIndexOf(UInt.MAX_VALUE)
    val longs: Int = ulongArrayOf(ULong.MAX_VALUE, 4294967295uL, ULong.MAX_VALUE, 4294967295uL).lastIndexOf(ULong.MAX_VALUE)
    println(bytes)
    println(shorts)
    println(ints)
    println(longs)
    println(ulongArrayOf(1uL, 4294967297uL).lastIndexOf(1uL))
    println(uintArrayOf(2u, 1u).lastIndexOf(UInt.MAX_VALUE))
    println(ubyteArrayOf().lastIndexOf(0u))
}

private fun caseArrayRandomOverloads() {
    val ints = intArrayOf(3, 1, 4, 1, 5, 9)
    println(ints.toList().contains(ints.random()))
    println(ints.toList().contains(ints.random(Random(42))))
    println(ints.randomOrNull() != null)
    println(ints.toList().contains(ints.randomOrNull(Random(7)) ?: -1))
    println(intArrayOf().randomOrNull() == null)
    try {
        intArrayOf().random()
        println(false)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }

    println(longArrayOf(2L).random() == 2L)
    println(byteArrayOf(5).randomOrNull() == 5.toByte())
    println(shortArrayOf(6).randomOrNull(Random(1)) == 6.toShort())
    println(charArrayOf('z').random() == 'z')
    println(booleanArrayOf(true).randomOrNull())
    println(floatArrayOf(1.5f).random() == 1.5f)
    println(doubleArrayOf(2.5).randomOrNull(Random(2)) == 2.5)

    val strings = arrayOf("a", "b", "c")
    println(strings.toList().contains(strings.randomOrNull() ?: "q"))
    println(strings.randomOrNull(Random(9)) != null)
    println(emptyArray<Int>().randomOrNull() == null)
    try {
        emptyArray<Int>().random()
        println(false)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }

    unsignedChecks()
}

private fun IntArray.indexOf(value: String): String = value
private fun IntArray.lastIndexOf(value: String): String = value
private fun IntArray.fill(value: String): String = value
private fun IntArray.sortedBy(value: String): String = value
private fun IntArray.sortedWith(value: String): String = value

private fun casePrimitiveArrayUserExtensions() {
    val a = intArrayOf(3, 1, 2)
    println(a.indexOf("user index"))
    println(a.lastIndexOf("user last index"))
    println(a.fill("user fill"))
    println(a.sortedBy("user sortedBy"))
    println(a.sortedWith("user sortedWith"))
    println(a.indexOf(1))
    println(a.lastIndexOf(1))
    println(a.sortedBy { it })
    println(a.sortedWith(compareBy { it }))
    a.fill(4, 0, 1)
    println(a.toList())
}

private open class Animal(val name: String)
private class Dog(name: String) : Animal(name)
private interface Speaker { fun speak(): String }
private class Parrot : Speaker { override fun speak() = "squawk" }

private inline fun tryStore(label: String, block: () -> Unit) {
    try {
        block()
        println("$label: stored")
    } catch (e: Exception) {
        println("$label: ${e::class.simpleName}")
    }
}

private fun caseArrayCopyStringComponents() {
    val unusual = "\uD800A\uDC00\u0000"
    val source: Array<Any?> = arrayOf(null, unusual, 7, "unreached")
    val target = arrayOf("old", "old", "old", "old")
    try {
        System.arraycopy(source, 0, target, 0, source.size)
        println("unexpected")
    } catch (e: ArrayStoreException) {
        println("partial")
    }
    val nullable: Array<out String?> = target
    println(nullable[0] == null)
    println(target[1].length)
    println(target[1][0].code)
    println(target[1][2].code)
    println(target[1][3].code)
    println(target[2])
    println(target[3])

    val texts = arrayOf("alpha", "beta")
    val sequences = arrayOfNulls<CharSequence>(2)
    val comparable = arrayOfNulls<Comparable<*>>(2)
    val objects = arrayOfNulls<Any>(2)
    System.arraycopy(texts, 0, sequences, 0, 2)
    System.arraycopy(texts, 0, comparable, 0, 2)
    System.arraycopy(texts, 0, objects, 0, 2)
    println(sequences[1])
    println(comparable[0])
    println(objects[1])

    val nested = arrayOf(arrayOf("kept"))
    try {
        System.arraycopy(texts, 0, nested, 0, 1)
    } catch (e: ArrayStoreException) {
        println(nested[0][0])
    }
}

private fun caseCovariantArrayViewStores() {
    val ints: Array<Number> = arrayOf(1, 2, 3)
    tryStore("c1") { (ints as Array<Any?>)[0] = "str" }
    val strs = arrayOf("a", "b")
    tryStore("c2") { (strs as Array<Any?>)[0] = 42 }
    val boxed: Array<Int> = intArrayOf(1).toTypedArray()
    tryStore("c3") { (boxed as Array<Any?>)[0] = "s2" }
    ints[0] = 7
    println(ints[0])
    strs[0] = "ok"
    println(strs[0])
    val anys: Array<Any> = arrayOf<Any>(1, "x")
    anys[0] = "str"
    anys[1] = 42
    println("${anys[0]} ${anys[1]}")
    val ia = intArrayOf(1, 2)
    ia[0] = 9
    println(ia[0])
    val m = arrayOf(1, 2)
    tryStore("set") { (m as Array<Any?>).set(0, "x") }
    val ns: Array<String?> = arrayOfNulls<String?>(2)
    ns[0] = "v"
    ns[1] = null
    println("${ns[0]} ${ns[1] == null}")
    val nums: Array<Number> = arrayOf<Number>(1, 2.5)
    nums[0] = 7
    nums[1] = 3.14
    println("${nums[0]} ${nums[1]}")
    tryStore("numstr") { (nums as Array<Any?>)[0] = "s" }
    val animals: Array<Animal> = arrayOf<Animal>(Dog("d"))
    animals[0] = Dog("d2")
    println(animals[0].name)
    tryStore("parrot") { (animals as Array<Any?>)[0] = Parrot() }
    val speakers: Array<Speaker> = arrayOf<Speaker>(Parrot())
    speakers[0] = Parrot()
    println(speakers[0].speak())
    tryStore("dogsp") { (speakers as Array<Any?>)[0] = Dog("x") }
    val chars = arrayOf('a', 'b')
    chars[0] = 'z'
    println(chars[0])
    tryStore("charint") { (chars as Array<Any?>)[0] = 1 }
    val longs = arrayOf(1L, 2L)
    longs[0] = 9L
    println(longs[0])
    tryStore("longdbl") { (longs as Array<Any?>)[0] = 1.5 }
    tryStore("longok") { (longs as Array<Any?>)[0] = 8L }
    val strs2 = arrayOf("a", "b")
    tryStore("fill") { (strs2 as Array<Any?>).fill(42) }
    val dst: Array<Any?> = arrayOfNulls<Any?>(2)
    (arrayOf(1, 2) as Array<Any?>).copyInto(dst)
    println("${dst[0]} ${dst[1]}")
    val nested = arrayOf(arrayOf(1), arrayOf(2))
    tryStore("nested-ok-type") { (nested as Array<Any?>)[0] = arrayOf(3) }
    tryStore("nested-bad") { (nested as Array<Any?>)[0] = "not-an-array" }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayGroupBy() {
    val source = uintArrayOf(UInt.MAX_VALUE, 0u, 2u, UInt.MAX_VALUE)
    val effects = mutableListOf<String>()
    val grouped: Map<String?, List<String?>> = source.groupBy(keySelector = {
        effects.add("k$it")
        if (it == UInt.MAX_VALUE) source[1] = 1u
        if (it == UInt.MAX_VALUE) "high" else null
    }, valueTransform = {
        effects.add("v$it")
        if (it == 2u) null else "$it"
    })
    println(effects.joinToString())
    println(grouped.keys.joinToString())
    println(grouped["high"]?.joinToString())
    println(grouped[null]?.joinToString())
    val normal: Map<Boolean, List<UInt>> = source.groupBy { it == UInt.MAX_VALUE }
    source[0] = 0u
    println(normal[true]?.joinToString())
    val bytes = ubyteArrayOf(255u)
    println(bytes.groupBy { 0 }[0]?.joinToString())
    println(bytes.groupBy({ 0 }, { "$it" })[0]?.joinToString())
    val shorts = ushortArrayOf(65535u)
    println(shorts.groupBy { 0 }[0]?.joinToString())
    println(shorts.groupBy({ 0 }, { "$it" })[0]?.joinToString())
    val longs = ulongArrayOf(ULong.MAX_VALUE)
    println(longs.groupBy { 0 }[0]?.joinToString())
    println(longs.groupBy({ 0 }, { "$it" })[0]?.joinToString())
    println(ulongArrayOf().groupBy { 0 }.size)
    println(unsignedArrayGroupByNonLocal())
    try {
        uintArrayOf(1u).groupBy({ "key" }, { throw IllegalArgumentException("transform") })
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayGroupByNonLocal(): String {
    uintArrayOf(1u).groupBy { return "non-local" }
    return "missed"
}

private fun caseIntArrayJoinToString() {
    println(arrayOf(7, 8, 9).joinToString("-"))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayPlusElement() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u)
    val added: UIntArray = source + UInt.MAX_VALUE
    added[1] = 7u
    println(source.joinToString())
    source[0] = 0u
    println(added.joinToString())
    val bytes: UByteArray = ubyteArrayOf(1u).plus(element = 255u)
    val shorts: UShortArray = ushortArrayOf(65535u) + 65534u.toUShort()
    val longs: ULongArray = ulongArrayOf(1uL) + ULong.MAX_VALUE
    val empty: ULongArray = ulongArrayOf() + ULong.MAX_VALUE
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(empty.joinToString())
}

private fun caseArrayJoinToStringDefault() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString())
    println(arr.joinToString { (it * 10).toString() })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayMapDestination() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u)
    val destination = mutableListOf<Any?>("seed")
    val mapped: MutableList<Any?> = source.mapTo(destination = destination, transform = {
        if (it == UInt.MAX_VALUE) source[1] = 9u
        if (it == 9u) null else it
    })
    mapped.add("tail")
    println(destination.joinToString())
    val indexed: MutableList<String> = source.mapIndexedTo(mutableListOf<String>()) { i, v -> "$i=$v" }
    println(indexed.joinToString())
    println(ubyteArrayOf(255u).mapTo(mutableListOf<String>()) { "$it" }.joinToString())
    println(ubyteArrayOf(255u).mapIndexedTo(mutableListOf<String>()) { i, v -> "$i:$v" }.joinToString())
    println(ushortArrayOf(65535u).mapTo(mutableListOf<UShort>()) { it }.joinToString())
    println(ushortArrayOf(65535u).mapIndexedTo(mutableListOf<String>()) { i, v -> "$i:$v" }.joinToString())
    println(ulongArrayOf(ULong.MAX_VALUE).mapTo(mutableListOf<ULong>()) { it }.joinToString())
    println(ulongArrayOf(ULong.MAX_VALUE).mapIndexedTo(mutableListOf<String>()) { i, v -> "$i:$v" }.joinToString())
    println(ulongArrayOf().mapIndexedTo(mutableListOf("untouched")) { _, _ -> "unexpected" }.joinToString())
    println(unsignedArrayMapDestinationNonLocal())
    val prefix = mutableListOf<String>()
    try {
        uintArrayOf(1u, 2u).mapTo(prefix) {
            if (it == 2u) throw IllegalArgumentException("transform")
            it.toString()
        }
    } catch (error: IllegalArgumentException) {
        println(prefix.joinToString())
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayMapDestinationNonLocal(): String {
    uintArrayOf(1u).mapIndexedTo(mutableListOf<String>()) { _, _ -> return "non-local" }
    return "missed"
}

private fun caseArrayJoinToStringSeparator() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString(" | "))
    println(arr.joinToString(",") { (it * 10).toString() })
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayAsIterable() {
    val ints = intArrayOf(1, 2)
    val iterable: Iterable<Int> = ints.asIterable()
    println(iterable.toList())
    ints[0] = 9
    println(iterable.toList())
    println(longArrayOf(3L, 4L).asIterable().toList())
    println(shortArrayOf(5, 6).asIterable().toList())
    println(byteArrayOf(7, 8).asIterable().toList())
    println(charArrayOf('a', 'b').asIterable().toList())
    println(booleanArrayOf(true, false).asIterable().toList())
    println(doubleArrayOf(1.5, 2.5).asIterable().toList())
    println(floatArrayOf(3.5f, 4.5f).asIterable().toList())
    println(ubyteArrayOf(1u, 2u).asIterable().toList())
    println(ushortArrayOf(3u, 4u).asIterable().toList())
    println(uintArrayOf(5u, 6u).asIterable().toList())
    println(ulongArrayOf(7uL, 8uL).asIterable().toList())
}

private fun Array<Int>.zip(other: String): String = other

private fun inlineArrayReturn(): Int {
    arrayOf(7).forEachIndexed { _, value -> return value }
    return 0
}

private class MutatingArrayIterable(private val array: Array<Int>) : Iterable<Int> {
    var pulls = 0
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private var index = 0
        override fun hasNext(): Boolean = index < 2
        override fun next(): Int {
            pulls++
            array[0] = 9
            return ++index
        }
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayAssociateWith() {
    val source = uintArrayOf(UInt.MAX_VALUE, 1u, UInt.MAX_VALUE)
    var visits = 0
    val map: Map<UInt, String?> = source.associateWith(valueSelector = {
        visits++
        if (visits == 1) source[1] = 9u
        if (it == 9u) null else "v$visits"
    })
    println(map.keys.joinToString())
    println(map.values.joinToString())
    source[0] = 0u
    val target = linkedMapOf<Any?, String?>("seed" to null)
    val filled: MutableMap<Any?, String?> = source.associateWithTo(destination = target, valueSelector = { "$it" })
    filled.put("tail", "end")
    println(target.keys.joinToString())
    println(target.values.joinToString())
    val bytes = ubyteArrayOf(255u)
    println(bytes.associateWith { "$it" }.keys.joinToString())
    println(bytes.associateWithTo(linkedMapOf<UByte, String>()) { "$it" }.values.joinToString())
    val shorts = ushortArrayOf(65535u)
    println(shorts.associateWith { "$it" }.keys.joinToString())
    println(shorts.associateWithTo(linkedMapOf<UShort, String>()) { "$it" }.values.joinToString())
    val longs = ulongArrayOf(ULong.MAX_VALUE)
    println(longs.associateWith { "$it" }.keys.joinToString())
    println(longs.associateWithTo(linkedMapOf<ULong, String>()) { "$it" }.values.joinToString())
    val empty = ulongArrayOf().associateWithTo(linkedMapOf(7uL to "seed")) { "unexpected" }
    println(empty.values.joinToString())
    println(unsignedArrayAssociateWithNonLocal())
    val prefix = linkedMapOf<UInt, String>()
    try {
        uintArrayOf(1u, 2u).associateWithTo(prefix) {
            if (it == 2u) throw IllegalArgumentException("selector")
            it.toString()
        }
    } catch (error: IllegalArgumentException) {
        println(prefix.keys.joinToString())
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayAssociateWithNonLocal(): String {
    uintArrayOf(1u).associateWith { return "non-local" }
    return "missed"
}

private fun caseArrayReduceRightIndexed() {
    val indices = mutableListOf<Int>()
    println(arrayOf(10, 20, 30, 40).reduceRightIndexed(operation = { index, value, accumulator ->
        indices.add(index)
        index + value - accumulator
    }))
    println(indices)
    println(arrayOf(1, 2, 3).reduceRightIndexed<Any, Int> { index, value, accumulator ->
        if (index == 0) "first:" + value else accumulator
    })
    val widened: Any = arrayOf(1, 2, 3).reduceRightIndexed { index: Int, value: Int, accumulator: Any ->
        if (index == 0) "inferred:" + value else accumulator
    }
    println(widened)
    println(arrayOf<String?>(null, "a", null).reduceRightIndexed { index, value, accumulator ->
        value ?: accumulator ?: index.toString()
    })
    println(arrayOf(7).reduceRightIndexed { _, _, _ -> error("singleton must not invoke the callback") })

    println(byteArrayOf(1, 2, 3).reduceRightIndexed { index, value, accumulator ->
        (index + value - accumulator).toByte()
    })
    println(shortArrayOf(1, 2, 3).reduceRightIndexed { index, value, accumulator ->
        (index + value - accumulator).toShort()
    })
    println(intArrayOf(1, 2, 3).reduceRightIndexed { index, value, accumulator ->
        index + value - accumulator
    })
    println(longArrayOf(1L, 2L, 3L).reduceRightIndexed { index, value, accumulator ->
        index + value - accumulator
    })
    println(floatArrayOf(1.5f, 2.5f, 3.5f).reduceRightIndexed { index, value, accumulator ->
        index + value - accumulator
    })
    println(doubleArrayOf(1.25, 2.5, 5.0).reduceRightIndexed { index, value, accumulator ->
        index + value - accumulator
    })
    println(charArrayOf('a', 'b', 'c').reduceRightIndexed { index, value, accumulator ->
        if (index == 0) accumulator else value
    })
    println(booleanArrayOf(true, false, true).reduceRightIndexed { index, value, accumulator ->
        if (index == 0) value && accumulator else value || accumulator
    })
    println(doubleArrayOf(3.5).reduceRightIndexed { _, _, _ -> error("singleton must not invoke the callback") })

    try {
        emptyArray<Int>().reduceRightIndexed { _, value, accumulator -> value + accumulator }
    } catch (error: UnsupportedOperationException) {
        println(error.message)
    }
    try {
        doubleArrayOf().reduceRightIndexed { _, value, accumulator -> value + accumulator }
    } catch (error: UnsupportedOperationException) {
        println(error.message)
    }
}

private fun caseArrayIterableExtensions() {
    println(inlineArrayReturn())
    println(arrayOf(1).zip("user"))
    val dropLive = arrayOf(1, 2)
    println(dropLive.dropWhile { dropLive[0] = 9; false })
    val zipLive = arrayOf(1)
    val zipOther = MutatingArrayIterable(zipLive)
    println(zipLive.zip(zipOther))
    println(zipOther.pulls)
    val zipTransformLive = arrayOf(1)
    val zipTransformOther = MutatingArrayIterable(zipTransformLive)
    println(zipTransformLive.zip(zipTransformOther) { left, right -> left + right })
    println(zipTransformOther.pulls)
    val zipEmpty = MutatingArrayIterable(arrayOf(1))
    println(emptyArray<Int>().zip(zipEmpty))
    println(zipEmpty.pulls)

    val nullableZipLeft: Array<Long?> = arrayOf(Long.MIN_VALUE, null, 7L)
    val nullableZipRight: Array<String?> = arrayOf(null, "right")
    val nullableArrayPairs: List<Pair<Long?, String?>> = nullableZipLeft.zip(nullableZipRight)
    val nullableIterablePairs: List<Pair<Long?, String?>> = nullableZipLeft.zip(nullableZipRight.asIterable())
    nullableZipLeft[0] = 0L
    nullableZipRight[0] = "changed"
    println(nullableArrayPairs)
    println(nullableIterablePairs)
    for (count in listOf(0, 1, 2, 3)) {
        for (fail in listOf("", "iterator", "has:0", "next:0", "next:1", "has:2")) {
            val source: Array<Long?> = Array<Long?>(count) { if (it == 0) Long.MIN_VALUE else null }
            val log = StringBuilder()
            var acquired = false
            val other: Iterable<String> = object : Iterable<String> {
                override fun iterator(): Iterator<String> {
                    if (acquired) throw IllegalStateException("second iterator")
                    acquired = true
                    val iterator = UnsignedZipTracingIterable(log, fail).iterator()
                    return object : Iterator<String> {
                        override fun hasNext(): Boolean = iterator.hasNext()
                        override fun next(): String {
                            val result = iterator.next()
                            if (source.isNotEmpty()) source[0] = 17L
                            return result
                        }
                    }
                }
            }
            try {
                val pairs: List<Pair<Long?, String>> = source.zip(other)
                println("object-array-zip:$count:$fail:$pairs:$log")
            } catch (e: IllegalStateException) {
                println("object-array-zip:$count:$fail:${e.message}:$log")
            }
        }
    }
    val a = arrayOf(1, 2, 3, 2)
    println(a.take(2))
    println(a.takeLast(2))
    println(a.takeWhile { it < 3 })

    val prefixSource: Array<Long?> = arrayOf(Long.MIN_VALUE, 2L, null, 4L)
    val prefixSeen = mutableListOf<Long?>()
    val prefixSnapshot: List<Long?> = prefixSource.takeWhile { value ->
        prefixSeen.add(value)
        if (value == Long.MIN_VALUE) {
            prefixSource[0] = null
            prefixSource[1] = 9L
        }
        if (value == null) prefixSource[1] = Long.MIN_VALUE
        value != null
    }
    println(prefixSeen)
    println(prefixSnapshot)
    prefixSource[0] = 17L
    prefixSource[1] = 18L
    println(prefixSnapshot)
    val singletonPrefixSource: Array<String?> = arrayOf("before", "stop")
    val singletonPrefix = singletonPrefixSource.takeWhile { value ->
        singletonPrefixSource[0] = null
        value != "stop"
    }
    println(singletonPrefix)
    println(arrayOf("stop").takeWhile { false })
    println(emptyArray<String?>().takeWhile { error("empty callback") })
    val failedPrefixSeen = mutableListOf<String?>()
    try {
        arrayOf<String?>("yes", null, "tail").takeWhile { value ->
            failedPrefixSeen.add(value)
            if (value == null) throw IllegalStateException("takeWhile-stop")
            true
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(failedPrefixSeen)
    fun nonlocalTakeWhile(): String {
        arrayOf<String?>("yes", null, "tail").takeWhile {
            if (it == null) return "takeWhile-nonlocal"
            true
        }
        return "missed"
    }
    println(nonlocalTakeWhile())
    println(a.drop(2))
    println(a.dropLast(2))
    println(a.dropWhile { it < 3 })
    println(a.slice(1..2))
    println(a.slice(listOf(3, 0, 3)))
    println(a.elementAt(2))
    println(a.elementAtOrNull(-1))
    println(a.elementAtOrNull(4))
    println(a.elementAtOrElse(8) { -it })
    println(a.getOrElse(-2) { -it })
    println(a.single { it == 3 })
    println(a.singleOrNull { it == 2 })
    println(arrayOf(7).random())
    println(a.sum())
    println(a.average())
    println(a.min())
    println(a.max())
    println(a.minOrNull())
    println(a.maxOrNull())
    println(a.foldRight("end") { value, acc -> "$value:$acc" })
    println(a.reduceRight { value, acc -> value - acc })
    println(a.reduceRight<Any, Int> { value, acc -> if (value == 2) acc else value })
    val widened: Any = a.reduceRight { value: Int, acc: Any -> if (value == 2) acc else "wide" }
    println(widened)
    println(a.scan(0) { acc, value -> acc + value })
    println(a.runningFold(10) { acc, value -> acc + value })
    println(a.distinct())
    println(a.toSet())
    val emptyObjectSet: Set<String?> = emptyArray<String?>().toSet()
    println(emptyObjectSet === emptySet<String?>())
    val singletonSource = arrayOf<String?>(null)
    val singletonSet: Set<String?> = singletonSource.toSet()
    singletonSource[0] = "changed"
    println(singletonSet.size)
    println(singletonSet.contains(null))
    println(singletonSet.contains("changed"))
    println(singletonSource.toList())
    val boxedSetSource = arrayOf<Long?>(Long.MIN_VALUE)
    val boxedSet: Set<Long?> = boxedSetSource.toSet()
    boxedSetSource[0] = null
    println(boxedSet.size)
    println(boxedSet.first())
    println(boxedSetSource.toList())
    val duplicateObjectSet: Set<String?> = arrayOf<String?>(null, "other", null).toSet()
    println(duplicateObjectSet.size)
    println(duplicateObjectSet.contains(null))
    println(duplicateObjectSet.contains("other"))
    println(a.toHashSet().size)
    println(a.toMutableSet())
    val target = mutableListOf(9)
    println(a.toCollection(target) === target)
    println(target)
    println(a.mapTo(mutableListOf(8)) { it * 2 })
    println(a.filterTo(mutableListOf(8)) { it > 1 })
    println(a.flatMapTo(mutableListOf(8)) { listOf(it, -it) })
    println(a.asIterable().toList())
    println(a.partition { it % 2 == 0 })
    println(a.groupBy { it % 2 })
    println(a.groupBy({ it % 2 }, { it * 10 }))

    class ResultGroupKey(val id: Int, val trace: MutableList<String>) {
        override fun hashCode(): Int {
            trace.add("H$id")
            return id
        }
        override fun equals(other: Any?): Boolean = other is ResultGroupKey && id == other.id
    }
    for (failValue in listOf(false, true)) {
        for (useDestination in listOf(false, true)) {
            val trace = mutableListOf<String>()
            val source: Array<Int?> = arrayOf(1, null, 3)
            val key: (Int?) -> ResultGroupKey? = { value ->
                trace.add("K$value")
                if (value == null) null else ResultGroupKey(value % 2, trace)
            }
            val transform: (Int?) -> Int? = { value ->
                trace.add("V$value")
                if (failValue && value == 1) error("group-value-stop")
                value
            }
            try {
                val grouped: Map<ResultGroupKey?, List<Int?>> =
                    if (useDestination) source.groupByTo(mutableMapOf<ResultGroupKey?, MutableList<Int?>>(), key, transform)
                    else source.groupBy(key, transform)
                println(grouped.entries.map { "${it.key?.id}:${it.value}" })
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            // Do not require a particular count of hashCode calls across map implementations.
            val firstValue = trace.indexOf("V1")
            println("array-group-result:$failValue:$useDestination:${firstValue >= 0 && trace.subList(0, firstValue).contains("H1")}")
        }
    }
    val plainGrouped: Map<Int?, List<String?>> = arrayOf<String?>("a", null, "b").groupBy { it?.length }
    println(plainGrouped)
    a.forEachIndexed { index, value -> println("$index:$value") }
    println(arrayOf(7).single())
    println(a.singleOrNull())
    println(a.zip(listOf("a", "b")))
    println(a.zip(listOf("a", "b")) { left, right -> "$left$right" })
    println(a.zip(arrayOf("a", "b")))
    println(a.zip(arrayOf("a", "b")) { left, right -> "$left$right" })
    println(a.flatMapTo(mutableListOf<Int>()) { sequenceOf(it, -it) })
    println(arrayOf(1.0, Double.NaN, 2.0).min().isNaN())
    println(arrayOf(1.0, Double.NaN, 2.0).maxOrNull()!!.isNaN())
    println(1.0 / arrayOf(0.0, -0.0).min())
    println(1.0 / arrayOf(-0.0, 0.0).max())
    println(arrayOf(1.0f, Float.NaN, 2.0f).minOrNull()!!.isNaN())
    println(arrayOf(1.0f, Float.NaN, 2.0f).max().isNaN())
    val empty = emptyArray<Int>()
    println(empty.take(3))
    println(empty.drop(3))
    println(empty.slice(2..1))
    println(empty.minOrNull())
    println(empty.maxOrNull())
    println(empty.sum())
    println(empty.average().isNaN())
    println(empty.runningFold(5) { acc, value -> acc + value })

    val emptyObjectFoldSource: Array<String?> = emptyArray()
    for (initial in listOf<Long?>(Long.MIN_VALUE, null)) {
        var calls = 0
        val folds: List<List<Long?>> = listOf(
            emptyObjectFoldSource.runningFold(initial) { acc, _ -> calls++; acc },
            emptyObjectFoldSource.runningFoldIndexed(initial) { _, acc, _ -> calls++; acc },
            emptyObjectFoldSource.scan(initial) { acc, _ -> calls++; acc },
            emptyObjectFoldSource.scanIndexed(initial) { _, acc, _ -> calls++; acc }
        )
        val canonical = listOf(initial)
        fun addOutcome(list: List<Long?>): String {
            return try {
                (list as MutableList<Long?>).add(7L)
                "added"
            } catch (_: UnsupportedOperationException) {
                "unsupported"
            } catch (_: ClassCastException) {
                "cast"
            }
        }
        println("array-empty-fold:$initial:$calls")
        val canonicalOutcome = addOutcome(canonical)
        for (folded in folds) {
            println(folded)
            println(addOutcome(folded) == canonicalOutcome)
        }
    }
    val liveFoldSource: Array<String?> = arrayOf(null, "tail")
    val liveFoldResult = liveFoldSource.runningFoldIndexed("seed") { index, acc, value ->
        if (index == 0) liveFoldSource[1] = "changed"
        "$acc:$value"
    }
    println(liveFoldResult)
    println(empty.zip(a))
    println(arrayOf<String?>(null, "x", null).distinct())
    println(arrayOf<String?>(null, "x").elementAtOrElse(0) { "fallback" })
    println(arrayOf<String?>(null, "x").single { it == null })
    val singleLive = arrayOf(1, 2)
    println(singleLive.single { singleLive[0] = 9; it == 1 })
    val singleOrNullLive = arrayOf(1, 2)
    println(singleOrNullLive.singleOrNull { singleOrNullLive[0] = 9; it == 1 })
    val live = arrayOf(1, 2)
    val view = live.asIterable()
    live[0] = 7
    println(view.toList())
    println(live.mapTo(mutableListOf<Int>()) { live[1] = 9; it })
    try { a.take(-1) } catch (e: IllegalArgumentException) { println("negative take") }
    try { a.drop(-1) } catch (e: IllegalArgumentException) { println("negative drop") }
    try { a.elementAt(4) } catch (e: IndexOutOfBoundsException) { println("bounds") }
    try { empty.reduceRight { x, y -> x + y } } catch (e: UnsupportedOperationException) { println(e.message) }
    try { empty.random() } catch (e: NoSuchElementException) { println(e.message) }
    try { empty.min() } catch (e: NoSuchElementException) { println("empty min") }
    try { a.single { it == 2 } } catch (e: IllegalArgumentException) { println("multiple") }
    try { a.single { it == 9 } } catch (e: NoSuchElementException) { println("absent") }
    println(arrayOf(1L, 2L, 3L).sum())
    println(arrayOf(1L, 2L, 3L).average())
    println(arrayOf(1.5, 2.5).sum())
    println(arrayOf(1.5, 2.5).average())
    println(arrayOf(1.5f, 2.5f).sum())
    println(arrayOf(1.5f, 2.5f).average())
    println(arrayOf(1.toByte(), 2.toByte()).sum())
    println(arrayOf(1.toByte(), 2.toByte()).average())
    println(arrayOf(1.toShort(), 2.toShort()).sum())
    println(arrayOf(1.toShort(), 2.toShort()).average())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayRightFolds() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u)
    val order = mutableListOf<UInt>()
    val ints: String = source.foldRight(initial = "end", operation = { value, acc ->
        order.add(value)
        if (value == 2u) source[0] = UInt.MAX_VALUE - 1u
        "$value:$acc"
    })
    val indexedInts: String = source.foldRightIndexed(initial = "end", operation = { index, value, acc ->
        "$index=$value:$acc"
    })
    val bytes: String = ubyteArrayOf(255u).foldRight("b") { v, a -> "$v$a" }
    val indexedBytes: String = ubyteArrayOf(255u).foldRightIndexed("b") { i, v, a -> "$i:$v$a" }
    val shorts: Int = ushortArrayOf(65535u, 1u).foldRight(2) { v, a -> v.toInt() - a }
    val indexedShorts: Int = ushortArrayOf(65535u, 1u).foldRightIndexed(2) { i, v, a -> v.toInt() - a + i }
    val longs: String? = ulongArrayOf(ULong.MAX_VALUE, 1uL).foldRight<String?>(null) { v, a -> "$v:${a ?: "nil"}" }
    val indexedLongs: String = ulongArrayOf(ULong.MAX_VALUE, 1uL).foldRightIndexed("end") { i, v, a -> "$i=$v:$a" }
    val empty: String? = ulongArrayOf().foldRightIndexed<String?>(null) { _, _, _ -> "unexpected" }
    println(order.joinToString())
    println(ints)
    println(indexedInts)
    println(bytes)
    println(indexedBytes)
    println(shorts)
    println(indexedShorts)
    println(longs)
    println(indexedLongs)
    println(empty == null)
    println(unsignedArrayRightFoldNonLocal())
    try {
        uintArrayOf(1u).foldRight(0) { _, _ -> throw IllegalArgumentException("operation") }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayRightFoldNonLocal(): String {
    uintArrayOf(1u).foldRightIndexed("seed") { _, _, _ -> return "non-local" }
    return "missed"
}

private fun caseArrayJoinToStringPrefixPostfix() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString(separator = ":", prefix = "[", postfix = "]"))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayPlusArray() {
    val first = uintArrayOf(UInt.MAX_VALUE, 2u)
    val second = uintArrayOf(3u, UInt.MAX_VALUE)
    val appended: UIntArray = first + second
    first[0] = 0u
    second[0] = 0u
    appended[1] = 7u
    println(first.joinToString())
    println(second.joinToString())
    println(appended.joinToString())
    val bytes: UByteArray = ubyteArrayOf(1u) + ubyteArrayOf(255u, 255u)
    val shortInput = ushortArrayOf(65535u)
    val shorts: UShortArray = shortInput.plus(elements = ushortArrayOf())
    shortInput[0] = 0u
    val longs: ULongArray = ulongArrayOf() + ulongArrayOf(ULong.MAX_VALUE, 1uL)
    val empty: ULongArray = ulongArrayOf() + ulongArrayOf()
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(empty.size)
}

private fun caseArrayJoinToStringEmpty() {
    val empty = emptyArray<Int>()
    println(empty.joinToString())
    println(empty.joinToString(prefix = "<", postfix = ">"))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayFilterDestination() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 0u)
    val destination = mutableListOf<Any?>("seed", null)
    val filtered: MutableList<Any?> = source.filterTo(destination = destination, predicate = {
        if (it == UInt.MAX_VALUE) {
            source[0] = 0u
            source[1] = 9u
        }
        it > 0u
    })
    filtered.add("tail")
    println(destination.joinToString())
    val rejected: MutableList<UInt> = source.filterNotTo(mutableListOf<UInt>()) { it == 0u }
    val indexed: MutableList<UInt> = source.filterIndexedTo(mutableListOf<UInt>()) { i, _ -> i == 1 }
    println(rejected.joinToString())
    println(indexed.joinToString())
    val bytes = ubyteArrayOf(255u, 1u)
    println(bytes.filterTo(mutableListOf<UByte>()) { it == 255u.toUByte() }.joinToString())
    println(bytes.filterNotTo(mutableListOf<UByte>()) { it == 255u.toUByte() }.joinToString())
    println(bytes.filterIndexedTo(mutableListOf<UByte>()) { i, _ -> i == 0 }.joinToString())
    val shorts = ushortArrayOf(1u, 65535u)
    println(shorts.filterTo(mutableListOf<UShort>()) { it == 65535u.toUShort() }.joinToString())
    println(shorts.filterNotTo(mutableListOf<UShort>()) { it == 1u.toUShort() }.joinToString())
    println(shorts.filterIndexedTo(mutableListOf<UShort>()) { i, _ -> i == 1 }.joinToString())
    val longs = ulongArrayOf(ULong.MAX_VALUE, 1uL)
    println(longs.filterTo(mutableListOf<ULong>()) { it == ULong.MAX_VALUE }.joinToString())
    println(longs.filterNotTo(mutableListOf<ULong>()) { it == 1uL }.joinToString())
    println(longs.filterIndexedTo(mutableListOf<ULong>()) { i, v -> i == 0 && v == ULong.MAX_VALUE }.joinToString())
    println(ulongArrayOf().filterIndexedTo(mutableListOf(7uL)) { _, _ -> false }.joinToString())
    println(unsignedArrayFilterDestinationNonLocal())
    val prefix = mutableListOf<UInt>()
    try {
        uintArrayOf(1u, 2u).filterNotTo(prefix) {
            if (it == 2u) throw IllegalArgumentException("predicate")
            false
        }
    } catch (error: IllegalArgumentException) {
        println(prefix.joinToString())
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayFilterDestinationNonLocal(): String {
    uintArrayOf(1u).filterIndexedTo(mutableListOf<UInt>()) { _, _ -> return "non-local" }
    return "missed"
}

private fun readonlyVarargArrayJoining(vararg values: String) {
    println(values.joinToString())
    println(values.joinToString("|", "<", ">", 2, "...") { it.uppercase() })
}

private fun caseListArrayJoinToStringEdgeCases() {
    val list: List<Int?> = listOf(1, null, 3)
    val array: Array<Int?> = arrayOf(1, null, 3)

    println(list.joinToString("|", "<", ">", 2, "..."))
    println(list.joinToString("|", "<", ">", 2, "...") { it.toString() })
    val listBuffer = StringBuilder("list:")
    list.joinTo(listBuffer, "|", "<", ">", 2, "...")
    println(listBuffer.toString())

    println(array.joinToString("|", "<", ">", 2, "..."))
    println(array.joinToString("|", "<", ">", 2, "...") { it.toString() })
    val arrayBuffer = StringBuilder("array:")
    array.joinTo(arrayBuffer, "|", "<", ">", 2, "...")
    println(arrayBuffer.toString())

    println(emptyList<Int>().joinToString("|", "<", ">", 2, "..."))
    println(emptyArray<Int>().joinToString("|", "<", ">", 2, "..."))
}

private fun caseLongArrayToMutableListPreservesMinValueInsteadOfNull() {
    val a = longArrayOf(Long.MIN_VALUE, 5L)
    println(a.toMutableList())
}

private fun caseUlongArrayToMutableListPreservesMaxValueUnsigned() {
    val a = ulongArrayOf(ULong.MAX_VALUE, 5uL)
    println(a.toMutableList())
}

private fun caseUintArrayToMutableListPreservesMaxValueUnsigned() {
    val a = uintArrayOf(UInt.MAX_VALUE, 5u)
    println(a.toMutableList())
}

private fun caseUbyteArrayToMutableListPreservesMaxValueUnsigned() {
    val a = ubyteArrayOf(UByte.MAX_VALUE, 5u)
    println(a.toMutableList())
}

private fun caseUshortArrayToMutableListPreservesMaxValueUnsigned() {
    val a = ushortArrayOf(UShort.MAX_VALUE, 5u)
    println(a.toMutableList())
}

private fun caseGenericArrayToMutableListStillWorks() {
    val a = arrayOf("x", "y", "z")
    val m = a.toMutableList()
    m.add("w")
    println(m)
}

private fun caseAsListViewsStorageWhileToMutableListCopiesIt() {
    val a = intArrayOf(1, 2, 3)
    val view = a.asList()
    val copy = a.toMutableList()
    a[0] = 99
    println(view)
    println(copy)
}

private fun reportFixedArrayViewRemoveOrNull(list: MutableList<String>) {
    try {
        println("firstOrNull:${list.removeFirstOrNull()}")
    } catch (e: UnsupportedOperationException) {
        println("firstOrNull:UnsupportedOperationException")
    }
    try {
        println("lastOrNull:${list.removeLastOrNull()}")
    } catch (e: UnsupportedOperationException) {
        println("lastOrNull:UnsupportedOperationException")
    }
}

private open class SharedSortKey(val rank: Int) : Comparable<SharedSortKey> {
    override fun compareTo(other: SharedSortKey): Int = rank.compareTo(other.rank)
}
private class SharedSortChild(rank: Int) : SharedSortKey(rank)
private fun caseSharedArraySortedBy() {
    val original = arrayOf("bb", null, "a", "cc", "d")
    var calls = 0
    val captured = 7
    val sorted = original.sortedBy { value ->
        calls += 1
        if (value == null) null else SharedSortChild(value.length + captured)
    }
    println(sorted)
    println(original.toList())
    println(calls > 0)
    var thrown = false
    try { arrayOf("a", "stop").sortedBy { if (it == "stop") throw IllegalStateException("stop"); it.length } }
    catch (e: IllegalStateException) { thrown = e.message == "stop" }
    println(thrown)
    val larger = Array(24) { "x".repeat(it % 4) + ":$it" }
    val large = larger.sortedBy { it.substringBefore(":").length + captured }
    println(large)
    val mutable = sorted as MutableList<String?>
    mutable[0] = "changed"
    println(sorted)
    try {
        mutable.add("extra")
        println("unexpected")
    } catch (e: UnsupportedOperationException) {
        println("fixed")
    }
    println(original.toList())
}

private class ArrayFilteringDestination(
    private val source: Array<Int?>,
    private val failAfterFirst: Boolean
) : AbstractMutableCollection<Int?>() {
    private val stored = mutableListOf<Int?>(91, 7, null, 7)
    val observed = mutableListOf<Boolean>()
    var bulkCalls = 0
    var clearCalls = 0
    override val size: Int get() = stored.size
    override fun iterator(): MutableIterator<Int?> = stored.iterator()
    override fun add(element: Int?): Boolean = stored.add(element)
    override fun clear() {
        clearCalls += 1
        stored.clear()
    }
    private fun filterBulk(elements: Collection<Int?>, retain: Boolean): Boolean {
        bulkCalls += 1
        if (source.isNotEmpty()) source[0] = 91
        val iterator = stored.iterator()
        var changed = false
        var index = 0
        while (iterator.hasNext()) {
            val item = iterator.next()
            val present = elements.contains(item)
            observed.add(present)
            if (present != retain) {
                iterator.remove()
                changed = true
            }
            if (index == 0 && source.size > 1) source[source.size - 1] = null
            if (index == 0 && failAfterFirst) throw IllegalStateException("filter bulk failure")
            index += 1
        }
        return changed
    }
    override fun removeAll(elements: Collection<Int?>): Boolean = filterBulk(elements, false)
    override fun retainAll(elements: Collection<Int?>): Boolean = filterBulk(elements, true)
}

private fun caseArrayFilteringLiveBulkView() {
    for (length in listOf(0, 1, 3, 4)) {
        for (retain in listOf(false, true)) {
            for (failAfterFirst in listOf(false, true)) {
                val source = Array<Int?>(length) { if (it % 2 == 0) 7 else null }
                val destination = ArrayFilteringDestination(source, failAfterFirst)
                val receiver: MutableCollection<Int?> = destination
                try {
                    println(if (retain) receiver.retainAll(source) else receiver.removeAll(source))
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(destination.bulkCalls)
                println(destination.clearCalls)
                println(destination.observed)
                println(destination.toList())
                println(source.contentToString())
            }
        }
    }
}

private fun caseFixedSizeObjectArrayView() {
    val backing = arrayOf("x", "y")
    val list = backing.asList() as MutableList<String>
    println(list.set(0, "a"))
    println(backing.contentToString())
    backing[1] = "b"
    println(list)
    reportFixedArrayViewRemoveOrNull(list)
    reportFixedArrayViewRemoveOrNull(emptyArray<String>().asList() as MutableList<String>)
    try {
        listOf("z").toCollection(list)
        println("iterable:unexpected")
    } catch (e: UnsupportedOperationException) {
        println("iterable:UnsupportedOperationException")
    }
    println(backing.contentToString())
}

private fun caseArrayAnyAllNoneCapturingAndEmpty() {
    val arr = arrayOf(1, 2, 3, 4, 5)
    val threshold = 3
    println(arr.any { it == threshold })
    println(arr.all { it < threshold })

    val empty = arrayOf<Int>()
    println(empty.any { it > 0 })
    println(empty.all { it > 0 })
    println(empty.none { it > 0 })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRight() {
    val visits = mutableListOf<String>()
    val source = uintArrayOf(UInt.MAX_VALUE, 10u, 2u)
    val reduced: UInt = source.reduceRight(operation = { value, acc ->
        visits.add("$value:$acc")
        if (value == 10u) source[0] = UInt.MAX_VALUE - 1u
        value - acc
    })
    val byte: UByte = ubyteArrayOf(255u).reduceRight { _, _ -> 0u }
    val short: UShort = ushortArrayOf(65535u).reduceRight { _, _ -> 0u }
    val long: ULong = ulongArrayOf(ULong.MAX_VALUE, 1uL).reduceRight { value, _ -> value }
    println(visits.joinToString())
    println(reduced)
    println(byte)
    println(short)
    println(long)
    println(unsignedArrayReduceRightNonLocal())
    try {
        ushortArrayOf().reduceRight { _, _ -> throw IllegalArgumentException("unexpected callback") }
    } catch (error: UnsupportedOperationException) {
        println(error.message)
    }
    try {
        uintArrayOf(5u, 3u).reduceRight { _, _ -> throw IllegalArgumentException("callback") }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightNonLocal(): String {
    uintArrayOf(2u, 1u).reduceRight { _, _ -> return "non-local" }
    return "missed"
}

private fun casePortableArrayFlatMap() {
    val arr = arrayOf(1, 2, 3)
    val result = arr.flatMap { x -> listOf(x, x * 10) }
    println(result)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeCount() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 0u)
    val prefix: List<UInt> = source.take(n = 2)
    val all: List<UInt> = source.take(100)
    source[0] = 0u
    val bytes: List<UByte> = ubyteArrayOf(255u, 2u).take(1)
    val shorts: List<UShort> = ushortArrayOf(65535u).take(1)
    val longs: List<ULong> = ulongArrayOf(ULong.MAX_VALUE, 1uL).take(1)
    println(prefix.joinToString())
    println(all.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.take(0).size)
    println(uintArrayOf().take(1).size)
    try {
        source.take(-2)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun casePortableArrayMapIndexed() {
    val arr = arrayOf(10, 20, 30)
    // index=0: 0+10=10; index=1: 1+20=21; index=2: 2+30=32
    println(arr.mapIndexed { index, value -> index + value })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeLastCount() {
    val source = uintArrayOf(2u, UInt.MAX_VALUE, 0u)
    val suffix: List<UInt> = source.takeLast(n = 2)
    val all: List<UInt> = source.takeLast(100)
    source[1] = 0u
    val bytes: List<UByte> = ubyteArrayOf(2u, 255u).takeLast(1)
    val shorts: List<UShort> = ushortArrayOf(65535u).takeLast(1)
    val longs: List<ULong> = ulongArrayOf(1uL, ULong.MAX_VALUE).takeLast(1)
    println(suffix.joinToString())
    println(all.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.takeLast(0).size)
    println(uintArrayOf().takeLast(1).size)
    try {
        source.takeLast(-2)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun casePortableArrayFilterIndexed() {
    val arr = arrayOf(10, 20, 30, 40)
    println(arr.filterIndexed { index, value -> index % 2 == 0 })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropCount() {
    val source = uintArrayOf(0u, 2u, UInt.MAX_VALUE)
    val slice: List<UInt> = source.drop(n = 1)
    val all: List<UInt> = source.drop(0)
    source[2] = 0u
    val bytes: List<UByte> = ubyteArrayOf(2u, 255u).drop(1)
    val shorts: List<UShort> = ushortArrayOf(65535u).drop(0)
    val longs: List<ULong> = ulongArrayOf(1uL, ULong.MAX_VALUE).drop(1)
    println(slice.joinToString())
    println(all.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.drop(Int.MAX_VALUE).size)
    println(uintArrayOf().drop(0).size)
    try {
        source.drop(Int.MIN_VALUE)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun casePortableArrayMapNotNull() {
    val arr = arrayOf(1, 2, 3, 4, 5)
    println(arr.mapNotNull { if (it % 2 == 0) it * 10 else null })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropLastCount() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 0u)
    val slice: List<UInt> = source.dropLast(n = 1)
    val all: List<UInt> = source.dropLast(0)
    source[0] = 0u
    val bytes: List<UByte> = ubyteArrayOf(255u, 2u).dropLast(1)
    val shorts: List<UShort> = ushortArrayOf(65535u).dropLast(0)
    val longs: List<ULong> = ulongArrayOf(ULong.MAX_VALUE, 1uL).dropLast(1)
    println(slice.joinToString())
    println(all.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.dropLast(Int.MAX_VALUE).size)
    println(uintArrayOf().dropLast(0).size)
    try {
        source.dropLast(Int.MIN_VALUE)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun casePortableArrayFilterNot() {
    val arr = arrayOf(1, 2, 3, 4, 5)
    println(arr.filterNot { it % 2 == 0 })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightIndexed() {
    val visits = mutableListOf<String>()
    val source = uintArrayOf(UInt.MAX_VALUE, 10u, 2u)
    val reduced: UInt = source.reduceRightIndexed(operation = { index, value, acc ->
        visits.add("$index:$value:$acc")
        if (index == 1) source[0] = UInt.MAX_VALUE - 1u
        value - acc + index.toUInt()
    })
    val byte: UByte = ubyteArrayOf(255u).reduceRightIndexed { _, _, _ -> 0u }
    val short: UShort = ushortArrayOf(65535u).reduceRightIndexed { _, _, _ -> 0u }
    val long: ULong = ulongArrayOf(ULong.MAX_VALUE, 1uL).reduceRightIndexed { _, value, _ -> value }
    println(visits.joinToString())
    println(reduced)
    println(byte)
    println(short)
    println(long)
    println(unsignedArrayReduceRightIndexedNonLocal())
    try {
        ushortArrayOf().reduceRightIndexed { _, _, _ -> throw IllegalArgumentException("unexpected callback") }
    } catch (error: UnsupportedOperationException) {
        println(error.message)
    }
    try {
        uintArrayOf(5u, 3u).reduceRightIndexed { _, _, _ -> throw IllegalArgumentException("callback") }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightIndexedNonLocal(): String {
    uintArrayOf(2u, 1u).reduceRightIndexed { _, _, _ -> return "non-local" }
    return "missed"
}

private fun casePortableArrayFilterNotNull() {
    val arr: Array<Int?> = arrayOf(1, null, 2, null, 3)
    println(arr.filterNotNull())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArraySliceRange() {
    val source = uintArrayOf(0u, UInt.MAX_VALUE, 2u)
    val slice: List<UInt> = source.slice(indices = 1..2)
    val all: List<UInt> = source.slice(0..2)
    source[1] = 0u
    val bytes: List<UByte> = ubyteArrayOf(2u, 255u).slice(1..1)
    val shorts: List<UShort> = ushortArrayOf(65535u).slice(0..0)
    val longs: List<ULong> = ulongArrayOf(1uL, ULong.MAX_VALUE).slice(1..1)
    println(slice.joinToString())
    println(all.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.slice(10..9).size)
    println(uintArrayOf().slice(IntRange.EMPTY).size)
    try {
        source.slice(2..3)
    } catch (error: IndexOutOfBoundsException) {
        println(error.message)
    }
}

private fun casePrimitiveArrayFlatMapRangeTransform() {
    println(intArrayOf(1, 2, 3).flatMap { 1..it })
    println(arrayOf(1, 2, 3).flatMap { 1..it })
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArraySliceIndices() {
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 0u)
    val order: Iterable<Int> = listOf(2, 0, 2, 1)
    val slice: List<UInt> = source.slice(indices = order)
    source[0] = 0u
    val bytes: List<UByte> = ubyteArrayOf(2u, 255u).slice(listOf(1, 0))
    val shorts: List<UShort> = ushortArrayOf(65535u).slice(listOf(0, 0))
    val longs: List<ULong> = ulongArrayOf(1uL, ULong.MAX_VALUE).slice(listOf(1, 1))
    println(slice.joinToString())
    println(bytes.joinToString())
    println(shorts.joinToString())
    println(longs.joinToString())
    println(source.slice(emptyList<Int>()).size)
    println(uintArrayOf().slice(emptyList<Int>()).size)
    try {
        source.slice(listOf(0, 3))
    } catch (error: ArrayIndexOutOfBoundsException) {
        println(error.message)
    }
    try {
        source.slice(listOf(-1))
    } catch (error: ArrayIndexOutOfBoundsException) {
        println(error.message)
    }
}

private fun caseCollectionPlusMinusRangeReceiver() {
    println((1..5).minus(3))
    println((1..5).plus(6))
    println((1..5).minus(listOf(1, 2)))
}

private class IterableArrayMinusKey(
    val id: Int,
    private val trace: MutableList<String>,
    private val fail: Boolean = false
) {
    override fun equals(other: Any?): Boolean {
        trace.add("eq:$id:" + (if (other is IterableArrayMinusKey) other.id.toString() else "null"))
        if (fail) error("equals:$id")
        return other is IterableArrayMinusKey && id <= other.id
    }
    override fun hashCode(): Int = id
    override fun toString(): String = id.toString()
}

private fun caseIterableMinusLiveArray() {
    for (mode in listOf("plain", "iterator-mutation", "next-mutation", "null-mutation", "source-throws", "empty-array")) {
        val trace = mutableListOf<String>()
        val values = listOf<String?>("a", null, "b", "a")
        val rhs = if (mode == "empty-array") emptyArray<String?>() else arrayOf<String?>("z", "b")
        var used = false
        val source: Iterable<String?> = Iterable {
            trace.add("iterator")
            if (used) error("second iterator")
            used = true
            if (mode == "iterator-mutation") rhs[0] = "a"
            val cursor = values.iterator()
            object : Iterator<String?> {
                var count = 0
                override fun hasNext(): Boolean {
                    trace.add("hasNext")
                    return cursor.hasNext()
                }
                override fun next(): String? {
                    trace.add("next")
                    val value = cursor.next()
                    if (mode == "next-mutation") rhs[count % rhs.size] = value
                    if (mode == "null-mutation" && count == 0) rhs[0] = null
                    if (mode == "source-throws" && count == 1) error("source failed")
                    count++
                    return value
                }
            }
        }
        try {
            println(source.minus(elements = rhs))
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(rhs.toList())
        println(trace)
    }
    for (fail in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val left: Iterable<IterableArrayMinusKey?> = listOf(IterableArrayMinusKey(1, trace, fail), null, IterableArrayMinusKey(3, trace))
        val rhs = arrayOf<IterableArrayMinusKey?>(IterableArrayMinusKey(2, trace), null)
        try {
            println(left.minus(elements = rhs))
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(trace)
    }
}

private fun caseArrayContainsSource() {
    val arr = arrayOf(1, 2, 3)
    println(arr.contains(2))
    println(arr.contains(4))
    println(arr.indexOf(2))
    println(arr.lastIndexOf(2))
}

private fun caseMigratedUIntRangeHOFExecution() {
    println((1u..5u).fold(10u) { accumulator, value -> accumulator + value })
    println((1u..5u).foldIndexed(10u) { index, accumulator, value -> accumulator + index.toUInt() + value })
    println((1u..5u).reduce { accumulator, value -> accumulator + value })
    println((1u..5u).reduceIndexed { index, accumulator, value -> accumulator + index.toUInt() + value })
    println((1u..5u).find { it % 2u == 0u })
    println((1u..5u).findLast { it % 2u == 0u })
    println((1u..5u).first { it > 3u })
    println((1u..5u).firstOrNull { it > 8u })
    println((1u..5u).last { it < 4u })
    println((1u..5u).lastOrNull { it > 8u })
    println((1u..5u).any { it == 5u })
    println((1u..5u).all { it > 0u })
    println((1u..5u).none { it > 5u })
    (1u..3u).forEach { print("$it ") }
    println()
}

private fun caseKsp1307ULongProgressionConstructor() {
    val positive = ULongProgression.fromClosedRange(2uL, 11uL, 3L)
    val samePositive = ULongProgression.fromClosedRange(2uL, 11uL, 3L)
    val negative = ULongProgression.fromClosedRange(10uL, 0uL, -3L)
    val emptyPositive = ULongProgression.fromClosedRange(5uL, 1uL, 1L)
    val emptyNegative = ULongProgression.fromClosedRange(1uL, 5uL, -1L)

    println("positive=${positive.first},${positive.last},${positive.step}")
    println("negative=${negative.first},${negative.last},${negative.step}")
    println("same=${positive.equals(samePositive)},${positive.hashCode() == samePositive.hashCode()}")
    println("empty=${emptyPositive == emptyNegative},${emptyPositive.hashCode()},${emptyNegative.hashCode()}")
    println("text=${positive.toString()},${negative.toString()}")
    println("iter=${positive.iterator().asSequence().toList()}")
    try {
        ULongProgression.fromClosedRange(1uL, 5uL, Long.MIN_VALUE)
    } catch (e: IllegalArgumentException) {
        println("min=${e.message}")
    }
}

private fun caseMigratedULongRangeHOFExecution() {
    println((1uL..5uL).fold(10uL) { accumulator, value -> accumulator + value })
    println((1uL..5uL).foldIndexed(10uL) { index, accumulator, value -> accumulator + index.toULong() + value })
    println((1uL..5uL).reduce { accumulator, value -> accumulator + value })
    println((1uL..5uL).reduceIndexed { index, accumulator, value -> accumulator + index.toULong() + value })
    println((1uL..5uL).find { it % 2uL == 0uL })
    println((1uL..5uL).findLast { it % 2uL == 0uL })
    println((1uL..5uL).first { it > 3uL })
    println((1uL..5uL).firstOrNull { it > 8uL })
    println((1uL..5uL).last { it < 4uL })
    println((1uL..5uL).lastOrNull { it > 8uL })
    println((1uL..5uL).any { it == 5uL })
    println((1uL..5uL).all { it > 0uL })
    println((1uL..5uL).none { it > 5uL })
    (1uL..3uL).forEach { print("$it ") }
    println()
}

private fun caseMigratedLongRangeHOFExecution() {
    println((1L..4L).mapIndexed { index, value -> index + value })
    println((1L..1L).mapIndexed { index, value -> index + value })
    println((1L..0L).mapIndexed { index, value -> index + value })

    println((1L..5L).mapNotNull { if (it % 2L == 0L) null else it })
    println((2L..2L).mapNotNull { if (it % 2L == 0L) null else it })
    println((1L..0L).mapNotNull { if (it % 2L == 0L) null else it })

    println((1L..4L).filterIndexed { index, _ -> index % 2 == 0 })
    println((10L..13L).filterIndexed { index, value -> index == 0 || value > 11L })
    println((1L..0L).filterIndexed { index, _ -> index % 2 == 0 })

    println((1L..6L).findLast { it % 2L == 0L })
    println((1L..5L).findLast { it > 10L })
    println((1L..0L).findLast { it % 2L == 0L })
    println((3L..3L).findLast { it == 3L })

    println((1L..4L).reduceIndexed { index, acc, value -> acc + index + value })
    println((5L..5L).reduceIndexed { index, acc, value -> acc + index + value })

    println((5L downTo 1L).first { it % 2L == 0L })
    println((5L downTo 1L).last { it % 2L == 0L })
    println((5L downTo 3L).mapIndexed { index, value -> index + value })
    println((1L..4L).average())
    println(ULong.MAX_VALUE.toLong())
    println(Long.MIN_VALUE.toULong())
    println((Long.MAX_VALUE.toULong() - Long.MIN_VALUE.toULong()) / Long.MAX_VALUE.toULong())
    for (n in listOf(0, 1, 2, 5, 9, Int.MAX_VALUE)) {
        println((Long.MAX_VALUE - 4..Long.MAX_VALUE).drop(n))
        println((Long.MIN_VALUE..Long.MIN_VALUE + 4).drop(n))
        println((Long.MIN_VALUE + 4 downTo Long.MIN_VALUE step 2).drop(n))
        println((Long.MAX_VALUE downTo Long.MAX_VALUE - 4 step 2).drop(n))
        println((Long.MIN_VALUE..Long.MAX_VALUE step Long.MAX_VALUE).drop(n))
        println((Long.MAX_VALUE downTo Long.MIN_VALUE step Long.MAX_VALUE).drop(n))
        println((1L..0L).drop(n))
        println((1L downTo 2L).drop(n))
        println((0L until 0L).drop(n))
        println((1L..9L step 3).drop(n))
    }
    try { (1L..0L).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1L downTo 2L).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
}

private fun caseMigratedUIntRangeMapFilterHOFExecution() {
    println((1u..5u).map { it * 2u })
    println((1u..5u).mapIndexed { index, value -> index.toUInt() + value })
    println((1u..5u).mapNotNull { if (it % 2u == 0u) null else it })
    println((1u..5u).filter { it % 2u == 1u })
    println((1u..5u).filterIndexed { index, _ -> index % 2 == 0 })
    println((1u..5u).filterNot { it % 2u == 0u })
    println((5u..1u).mapNotNull { it })
    println((5u..1u).filterIndexed { index, _ -> index == 0 })
    println((5u downTo 1u).mapIndexed { index, value -> index.toUInt() + value })
    println((5u downTo 1u).filterNot { it % 2u == 0u })
}

private fun caseMigratedUIntRangeIteratorStepAndWindowingExecution() {
    println((1u..5u).take(3))
    println((1u..5u).drop(2))
    println(UInt.MAX_VALUE.toLong())
    println(0x80000000u.toLong())
    for (n in listOf(0, 1, 2, 5, 9, Int.MAX_VALUE)) {
        println((UInt.MAX_VALUE - 4u..UInt.MAX_VALUE).drop(n))
        println((0u..4u).drop(n))
        println((0x7FFFFFFEu..0x80000002u).drop(n))
        println((4u downTo 0u step 2).drop(n))
        println((UInt.MAX_VALUE downTo UInt.MAX_VALUE - 4u step 2).drop(n))
        println((0u..UInt.MAX_VALUE step Int.MAX_VALUE).drop(n))
        println((UInt.MAX_VALUE downTo 0u step Int.MAX_VALUE).drop(n))
        println((1u..0u).drop(n))
        println((1u downTo 2u).drop(n))
        println((0u until 0u).drop(n))
        println((1u..9u step 3).drop(n))
    }
    try { (1u..0u).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1u downTo 2u).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    println((1u..5u).chunked(2))
    println((1u..5u).windowed(3))
    println((1u..5u).windowed(3, 2, true))
    for (partial in listOf(false, true)) {
        for (size in listOf(2, Int.MAX_VALUE - 1, Int.MAX_VALUE)) {
            for (step in listOf(1, 2, Int.MAX_VALUE)) {
                println((1..5).windowed(size, step, partial))
                println((5 downTo 1 step 2).windowed(size, step, partial))
                println((1u..5u).windowed(size, step, partial))
                println((5u downTo 1u step 2).windowed(size, step, partial))
                println((1uL..5uL).windowed(size, step, partial))
                println((5uL downTo 1uL step 2).windowed(size, step, partial))
            }
        }
    }
    for (size in listOf(-1, 0)) {
        try { (1..5).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
        try { (5 downTo 1).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
        try { (1u..5u).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
        try { (5u downTo 1u).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
        try { (1uL..5uL).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
        try { (5uL downTo 1uL).windowed(size, size) } catch (e: IllegalArgumentException) { println(e.message) }
    }
    println((1u..5u step 2).take(2))
    println((5u downTo 1u).windowed(2, 2, true))
    for (value in 1u..5u) print("$value ")
    println()
}

private fun caseMigratedULongRangeIteratorStepAndWindowingExecution() {
    println((1UL..5UL).take(3))
    println((1UL..5UL).drop(2))
    println((1UL..5UL).chunked(2))
    println((1UL..5UL).windowed(3))
    println((1UL..5UL).windowed(3, 2, true))
    println((1UL..5UL step 2).take(2))
    println((5UL downTo 1UL).windowed(2, 2, true))
    for (value in 1UL..5UL) print("$value ")
    println()
    println((0UL..ULong.MAX_VALUE step 3).last)
    for (n in listOf(0, 1, 2, 6)) {
        println((Int.MAX_VALUE - 4..Int.MAX_VALUE).take(n))
        println((Int.MIN_VALUE + 4 downTo Int.MIN_VALUE step 2).take(n))
        println((Long.MIN_VALUE..Long.MIN_VALUE + 4).take(n))
        println((Long.MAX_VALUE downTo Long.MAX_VALUE - 4 step 2).take(n))
        println(('a'..'e').take(n))
        println(('e' downTo 'a' step 2).take(n))
        println((UInt.MAX_VALUE - 4u..UInt.MAX_VALUE).take(n))
        println((UInt.MAX_VALUE downTo UInt.MAX_VALUE - 4u step 2).take(n))
        println((ULong.MAX_VALUE - 4uL..ULong.MAX_VALUE).take(n))
        println((ULong.MAX_VALUE downTo ULong.MAX_VALUE - 4uL step 2).take(n))
    }
    println((1..0).take(0) === emptyList<Int>())
    println((1 downTo 2).take(0) === emptyList<Int>())
    println((1L..0L).take(0) === emptyList<Long>())
    println((1L downTo 2L).take(0) === emptyList<Long>())
    println(('z'..'a').take(0) === emptyList<Char>())
    println(('a' downTo 'z').take(0) === emptyList<Char>())
    println((1u..0u).take(0) === emptyList<UInt>())
    println((1u downTo 2u).take(0) === emptyList<UInt>())
    println((1uL..0uL).take(0) === emptyList<ULong>())
    println((1uL downTo 2uL).take(0) === emptyList<ULong>())
    try { (1..0).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1 downTo 2).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1L..0L).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1L downTo 2L).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { ('z'..'a').take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { ('a' downTo 'z').take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1u..0u).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1u downTo 2u).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1uL..0uL).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1uL downTo 2uL).take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
}

private fun caseMigratedULongRangeStepNearMaxValueDoesNotWrap() {
    val nearMax = (ULong.MAX_VALUE - 4uL)..ULong.MAX_VALUE step 3
    println(nearMax.toList())
    println((Int.MAX_VALUE - 3..Int.MAX_VALUE).toList())
    println((Int.MIN_VALUE + 4 downTo Int.MIN_VALUE step 2).toList())
    println((Long.MIN_VALUE..Long.MIN_VALUE + 3).toList())
    println((Long.MAX_VALUE downTo Long.MAX_VALUE - 4 step 2).toList())
    println(('\uFFFC'..'\uFFFF').toList().map { it.code })
    println(('\u0004' downTo '\u0000' step 2).toList().map { it.code })
    println((UInt.MAX_VALUE - 3u..UInt.MAX_VALUE).toList())
    println((4u downTo 0u step 2).toList())
    println((ULong.MAX_VALUE - 3uL..ULong.MAX_VALUE).toList())
    println((4uL downTo 0uL step 2).toList())
    println((1..0).toList())
    println((1 downTo 2).toList())
    println((1L..0L).toList())
    println((1L downTo 2L).toList())
    println(('z'..'a').toList())
    println(('a' downTo 'z').toList())
    println((1u..0u).toList())
    println((1u downTo 2u).toList())
    println((1uL..0uL).toList())
    println((1uL downTo 2uL).toList())
    println((0 until 0).toList())
    println((0L until 0L).toList())
    println(((ULong.MAX_VALUE - 1uL)..ULong.MAX_VALUE step 3).toList())
    println((ULong.MAX_VALUE downTo (ULong.MAX_VALUE - 5uL) step 2).toList())
    println(nearMax.take(1))
    println(nearMax.drop(1))
    println(nearMax.chunked(1))
    println(nearMax.windowed(2, 1, true))
    for (value in (ULong.MAX_VALUE - 4uL)..ULong.MAX_VALUE step 3) print("$value ")
    println()
}

private fun IntRange.endExclusive(): Int = 99

private fun printFailure(operation: () -> Unit) {
    try {
        operation()
    } catch (e: NoSuchElementException) {
        println(e.message)
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

fun printEmpty(label: String, progression: LongProgression) {
    try {
        progression.first()
        println("$label:first-returned")
    } catch (error: NoSuchElementException) {
        println("$label:first=${error.message}")
    }
    try {
        progression.last()
        println("$label:last-returned")
    } catch (error: NoSuchElementException) {
        println("$label:last=${error.message}")
    }
    println("$label:orNull=${progression.firstOrNull()},${progression.lastOrNull()}")
}

private fun caseKsp1286LongProgressionEndpoints() {
    val positive = LongProgression.fromClosedRange(2L, 11L, 3)
    val negative = 10L downTo -10L step 3
    val emptyPositive = LongProgression.fromClosedRange(5L, 1L, 1)
    val emptyNegative = LongProgression.fromClosedRange(1L, 5L, -1)
    val minValue = LongProgression.fromClosedRange(Long.MIN_VALUE, Long.MIN_VALUE, 1)
    val maxValue = LongProgression.fromClosedRange(Long.MAX_VALUE, Long.MAX_VALUE, 1)

    println("properties=${positive.first},${positive.last}")
    println("positive=${positive.first().toString()},${positive.firstOrNull()},${positive.last().toString()},${positive.lastOrNull()}")
    println("negative=${negative.first().toString()},${negative.firstOrNull()},${negative.last().toString()},${negative.lastOrNull()}")
    println("min=${minValue.first().toString()},${minValue.firstOrNull()},${minValue.last().toString()},${minValue.lastOrNull()}")
    println("max=${maxValue.first().toString()},${maxValue.firstOrNull()},${maxValue.last().toString()},${maxValue.lastOrNull()}")
    printEmpty("positive", emptyPositive)
    printEmpty("negative", emptyNegative)
}

fun printEmpty(label: String, progression: UIntProgression) {
    try {
        progression.first()
        println("$label:first-returned")
    } catch (error: NoSuchElementException) {
        println("$label:first=${error.message}")
    }
    try {
        progression.last()
        println("$label:last-returned")
    } catch (error: NoSuchElementException) {
        println("$label:last=${error.message}")
    }
    println("$label:orNull=${progression.firstOrNull()},${progression.lastOrNull()}")
}

private fun caseKsp1289UIntProgressionEndpoints() {
    val positive = UIntProgression.fromClosedRange(2u, 11u, 3)
    val negative = 10u downTo 1u step 3
    val emptyPositive = UIntProgression.fromClosedRange(10u, 1u, 3)
    val emptyNegative = UIntProgression.fromClosedRange(1u, 10u, -3)
    val minValue = UIntProgression.fromClosedRange(UInt.MIN_VALUE, UInt.MIN_VALUE, 1)
    val maxValue = UIntProgression.fromClosedRange(UInt.MAX_VALUE, UInt.MAX_VALUE, 1)

    println("properties=${positive.first},${positive.last}")
    println("positive=${positive.first().toString()},${positive.firstOrNull()},${positive.last().toString()},${positive.lastOrNull()}")
    println("negative=${negative.first().toString()},${negative.firstOrNull()},${negative.last().toString()},${negative.lastOrNull()}")
    println("min=${minValue.first().toString()},${minValue.firstOrNull()},${minValue.last().toString()},${minValue.lastOrNull()}")
    println("max=${maxValue.first().toString()},${maxValue.firstOrNull()},${maxValue.last().toString()},${maxValue.lastOrNull()}")
    printEmpty("positive", emptyPositive)
    printEmpty("negative", emptyNegative)
}

fun probe(label: String, progression: ULongProgression) {
    try {
        println("$label:first=${progression.first().toString()}")
    } catch (error: NoSuchElementException) {
        println("$label:first=${error.message}")
    }
    try {
        println("$label:last=${progression.last().toString()}")
    } catch (error: NoSuchElementException) {
        println("$label:last=${error.message}")
    }
    println("$label:orNull=${progression.firstOrNull()},${progression.lastOrNull()}")
}

private fun caseKsp1291ULongProgressionEndpoints() {
    val positive = ULongProgression.fromClosedRange(2uL, 11uL, 3)
    val negative = 10uL downTo 0uL step 3
    val emptyPositive = ULongProgression.fromClosedRange(5uL, 1uL, 1)
    val emptyNegative = ULongProgression.fromClosedRange(1uL, 5uL, -1)
    val minValue = ULongProgression.fromClosedRange(ULong.MIN_VALUE, ULong.MIN_VALUE, 1)
    val maxValue = ULongProgression.fromClosedRange(ULong.MAX_VALUE, ULong.MAX_VALUE, 1)

    println("properties=${positive.first},${positive.last}")
    println("positive=${positive.first().toString()},${positive.firstOrNull()},${positive.last().toString()},${positive.lastOrNull()}")
    println("negative=${negative.first().toString()},${negative.firstOrNull()},${negative.last().toString()},${negative.lastOrNull()}")
    println("min=${minValue.first().toString()},${minValue.firstOrNull()},${minValue.last().toString()},${minValue.lastOrNull()}")
    println("max=${maxValue.first().toString()},${maxValue.firstOrNull()},${maxValue.last().toString()},${maxValue.lastOrNull()}")
    probe("emptyPositive", emptyPositive)
    probe("emptyNegative", emptyNegative)
}

private fun caseMigratedRangePropertyReadsAndExplicitExtremaHaveDistinctSemantics() {
    val range = 2..5
    println(range.start)
    println(range.endInclusive)
    println(range.endExclusive)
    println(range.endExclusive())
    println(range.first)
    println(range.last)
    println(range.step)
    val ulongRange = 9223372036854775808uL..9223372036854775810uL
    println(ulongRange.endInclusive)
    println(ulongRange.endExclusive)
    printFailure { println((ULong.MAX_VALUE..ULong.MAX_VALUE).endExclusive) }

    val ints: IntProgression = 5 downTo 1 step 2
    val longs: LongProgression = 1L..10000000000L step 4294967299L
    val chars: CharProgression = 'f' downTo 'a' step 2
    val uints: UIntProgression = 6u downTo 0u step 3
    val ulongs: ULongProgression = 10000000000uL downTo 1uL step 4294967299L
    println(ints.step)
    println(longs.step)
    println(chars.step)
    println(uints.step)
    println(ulongs.step)
    println(longs.first())
    println(chars.last())
    println("${longs.first}:${longs.last}")
    println("${chars.first}:${chars.last}")
    println("${uints.first}:${uints.first()}:${uints.last}:${uints.last()}")
    println("${ulongRange.first}:${ulongRange.first()}:${ulongRange.last}:${ulongRange.last()}")

    val empty: IntProgression = 1 downTo 2
    printFailure { println(empty.first()) }
    printFailure { println(empty.last()) }
    val emptyLongs: LongProgression = 1L downTo 2L
    printFailure { println(emptyLongs.last()) }
    val emptyChars: CharProgression = 'a' downTo 'b'
    printFailure { println(emptyChars.first()) }
    val emptyUInts: UIntProgression = 1u downTo 2u
    printFailure { println(emptyUInts.last()) }
    val emptyULongs: ULongProgression = 1uL downTo 2uL
    printFailure { println(emptyULongs.first()) }
}

fun firstOf(range: IntRange): Int = range.first()
fun lastOf(range: IntRange): Int = range.last()

private fun caseMigratedEmptyRangeFirstLastThrowNoSuchElementException() {
    println((1..4).first())
    println((1..4).last())
    println((1..0).first)
    println((1..0).last)

    try {
        println((1..0).first())
    } catch (e: NoSuchElementException) {
        println("empty-first")
    }
    try {
        println((1..0).last())
    } catch (e: NoSuchElementException) {
        println("empty-last")
    }
    try {
        println((0 until 0).first())
    } catch (e: NoSuchElementException) {
        println("until-first")
    }
    try {
        println(firstOf(1..0))
    } catch (e: NoSuchElementException) {
        println("param-first")
    }
    try {
        println(lastOf(1..0))
    } catch (e: NoSuchElementException) {
        println("param-last")
    }

    println((1..0).firstOrNull())
    println((1..0).lastOrNull())
    try {
        println((1..0).first { it > 0 })
    } catch (e: NoSuchElementException) {
        println("pred-first")
    }
    try {
        println((1..0).last { it > 0 })
    } catch (e: NoSuchElementException) {
        println("pred-last")
    }

    try {
        println((1L..0L).first())
    } catch (e: NoSuchElementException) {
        println("long-first")
    }
    try {
        println(('b'..'a').first())
    } catch (e: NoSuchElementException) {
        println("char-first")
    }
    try {
        println((1u..0u).first())
    } catch (e: NoSuchElementException) {
        println("uint-first")
    }
    try {
        println((1uL..0uL).last())
    } catch (e: NoSuchElementException) {
        println("ulong-last")
    }
}

private fun caseMigratedCharAndLongRangeWindowedExecution() {
    println(('a'..'e').windowed(2))
    println(('a'..'e' step 2).windowed(2))
    println((1L..5L).windowed(2))
    println((5L downTo 1L).windowed(2))
}

private fun caseMigratedIntRangeWindowedNamedPartialWindowsUsesDefaultStep() {
    println((1..6).windowed(4, partialWindows = false))
    println((1..5).windowed(3, partialWindows = true))
    println((1..6).windowed(4, step = 2, partialWindows = true))
    println((1..6).windowed(4, step = 2, true))
    println((1..6).windowed(step = 2, size = 4))
}

class GenericArrayCastValue(val x: Int)

private fun caseGenericArrayCastFromAny() {
    val arr: Any = arrayOf("zzz")
    try {
        val x = (arr as Array<GenericArrayCastValue>)[0].x
        println("FAIL: $x")
    } catch (e: ClassCastException) {
        println("caught ClassCastException")
    }
}

data class GenericArrayCastData(val x: String)

private interface ReadonlyReductionValue {
    val trace: String
}

private class ReadonlyReductionItem(override val trace: String) : ReadonlyReductionValue
private class ReadonlyReductionResult(override val trace: String) : ReadonlyReductionValue

private fun readonlyVarargArrayReductions(vararg values: ReadonlyReductionItem) {
    val reduced: ReadonlyReductionValue = values.reduce { acc: ReadonlyReductionValue, value ->
        ReadonlyReductionResult(acc.trace + ":" + value.trace)
    }
    val indexed = values.reduceIndexed<ReadonlyReductionValue, ReadonlyReductionItem> { index, acc, value ->
        ReadonlyReductionResult(acc.trace + ":" + index + "=" + value.trace)
    }
    println(reduced.trace)
    println(indexed.trace)
    val empty = emptyArray<ReadonlyReductionItem>()
    println(empty.reduceOrNull { a, _ -> a })
    println(empty.reduceIndexedOrNull { _, a, _ -> a })
}

private fun caseCodegenArrayReduceComputesSum() {
    val arr = arrayOf(1, 2, 3)
    println(arr.reduce { acc, x -> acc + x })
}

private fun caseCodegenArrayReduceOrNullReturnsValueForNonEmptyArray() {
    val arr = arrayOf(1, 2, 3)
    println(arr.reduceOrNull { acc, x -> acc + x })
}

private fun caseCodegenArrayReduceIndexedAccumulatesWithIndex() {
    val arr = arrayOf(1, 2, 3)
    // index=1: acc=1, x=2 → 1+2*1=3
    // index=2: acc=3, x=3 → 3+3*2=9
    println(arr.reduceIndexed { index, acc, x -> acc + x * index })
}

private fun readonlyVarargArrayFolds(vararg values: String) {
    println(values.fold("seed") { acc, value -> "$acc:$value" })
    println(values.foldIndexed(0) { index, acc, value -> acc + value.length * index })
}

private fun caseCodegenArrayFoldComputesSumWithInitial() {
    val arr = arrayOf(1, 2, 3)
    println(arr.fold(10) { acc, x -> acc + x })
}

private fun caseCodegenArrayFoldIndexedAccumulatesWithIndexAndInitial() {
    val arr = arrayOf(1, 2, 3)
    // index=0: acc=0, x=1 → 0+1*0=0
    // index=1: acc=0, x=2 → 0+2*1=2
    // index=2: acc=2, x=3 → 2+3*2=8
    println(arr.foldIndexed(0) { index, acc, x -> acc + x * index })
}

fun CharArray.arrayReceiverProbeBareSize(): Int = size
fun CharArray.arrayReceiverProbeExplicitSize(): Int = this.size
fun IntArray.arrayReceiverProbeBareSize(): Int = size
fun IntArray.arrayReceiverProbeExplicitSize(): Int = this.size
fun IntArray.arrayReceiverProbeLocalSize(): Int {
    val size = 41
    return size
}
fun String.arrayReceiverProbeBareLength(): Int = length
class ArrayReceiverProbeBox(val size: Int) {
    fun arrayReceiverProbeBareSize(): Int = size
}

private fun readonlyVarargArrayPredicates(vararg values: String) {
    println(values.firstOrNull { it.startsWith("pre") })
    println(values.last { it.startsWith("pre") })
    println(values.lastOrNull { it == "missing" })
    println(values.none { it == "missing" })
    println(values.count { it.startsWith("pre") })
}

private fun case_migrated_primitive_array_bare_and_explicit_size() {
    val chars = charArrayOf('a', 'b', 'c', 'd')
    val ints = intArrayOf(2, 4, 6)
    println("${chars.arrayReceiverProbeBareSize()}:${chars.arrayReceiverProbeExplicitSize()}")
    println("${ints.arrayReceiverProbeBareSize()}:${ints.arrayReceiverProbeExplicitSize()}")
    println("${charArrayOf().arrayReceiverProbeBareSize()}:${intArrayOf().arrayReceiverProbeBareSize()}")
    println("${"abc".arrayReceiverProbeBareLength()}:${ArrayReceiverProbeBox(27).arrayReceiverProbeBareSize()}")
    println(ints.arrayReceiverProbeLocalSize())
}

// KUU-1226: Inline selector results must be unboxed before Double arithmetic.
private fun case_migrated_array_sum_of_double_selector_representations() {
    val values = arrayOf("a", "bb", "ccc")
    println(values.sumOf { it.length.toDouble() })
    val selector: (String) -> Double = { it.length.toDouble() / 2.0 - 1.25 }
    println(values.sumOf(selector))
    val offset = 0.25
    println(values.sumOf { if (it.length > 1) it.length.toDouble() + offset else -0.5 })
    println(emptyArray<String>().sumOf { it.length.toDouble() })
    println(arrayOf(-1.5, 0.25, 2.0).sumOf { it })
}

private fun case_migrated_list_to_typed_array() {
    val array = listOf(3, 1, 2).toTypedArray()
    println(array.size)
    println(array[0])
    println(array[2])
    println(array.toList())
}

fun <T> Array<T>.arrayProbeGetLength(): Int = size
fun Any.arrayProbeGetLength(): Int = if (this is Array<*>) size else -1

fun arrayProbeReceiverBox(): String {
    val array1: Array<String> = arrayOf("1", "2", "3")
    val array2: Any = arrayOf("1", "2", "3")
    if (array1.arrayProbeGetLength() + array2.arrayProbeGetLength() != 6) return "FAILURE"
    if ((42 as Any).arrayProbeGetLength() != -1) return "FAILURE"
    return "OK"
}

private fun case_migrated_any_receiver_array_extension_overload() {
    println(arrayProbeReceiverBox())
}

@Suppress("DEPRECATION")
private fun escapeArrayDeprecatedSum(values: Array<Int>, double: Boolean): Int {
    if (double) values.sumByDouble { if (it == 2) return 2; it.toDouble() }
    else values.sumBy { if (it == 2) return 2; it }
    return -1
}

@Suppress("DEPRECATION")
private fun caseCodegenArrayAsIterableAndSumOfOverloads() {
    val values = arrayOf("a", "bb", "ccc")
    println(values.asIterable().joinToString(","))
    println(values.sumOf { it.length })
    println(values.sumOf { it.length.toLong() })
    println(values.sumOf { it.length.toDouble() })
    println(values.sumOf { it.length.toUInt() })
    println(values.sumOf { it.length.toULong() })
    println(booleanArrayOf(true, false, true).sumOf { if (it) 1L else 0L })
    println(byteArrayOf(1, 2, 3).sumOf { it.toDouble() })
    println(shortArrayOf(1, 2, 3).sumOf { it.toInt() })
    println(intArrayOf(1, 2, 3).sumOf { it.toUInt() })
    println(longArrayOf(1L, 2L, 3L).sumOf { it.toULong() })
    println(floatArrayOf(1f, 2f, 3f).sumOf { it.toDouble() })
    println(doubleArrayOf(1.0, 2.0, 3.0).sumOf { it.toLong() })
    println(doubleArrayOf().sumOf { it.toUInt() })
    val intSelector: (Int) -> Int = { if (it == 1) Int.MAX_VALUE else it }
    println(arrayOf(1, 2).sumBy(intSelector))
    println(emptyArray<Int>().sumBy { error("unexpected") })
    val doubleSelector: (Double) -> Double = { it }
    println(arrayOf(1.0e16, 1.0, -1.0e16).sumByDouble(doubleSelector))
    println(arrayOf(-0.0).sumByDouble(doubleSelector).toRawBits())
    println(arrayOf(Double.NaN, 1.0).sumByDouble(doubleSelector).isNaN())
    println(emptyArray<Double>().sumByDouble { error("unexpected") }.toRawBits())
    for (double in listOf(false, true)) {
        val input = arrayOf<Int?>(1, null, 3)
        val events = mutableListOf<Int?>()
        fun observed(item: Int?): Int {
            events.add(item)
            if (item == 1) input[1] = 5
            if (item == 3) error("stop")
            return item ?: 0
        }
        try {
            if (double) println(input.sumByDouble { observed(it).toDouble() })
            else println(input.sumBy { observed(it) })
        } catch (e: IllegalStateException) { println(e.message) }
        println(events)
        println(escapeArrayDeprecatedSum(arrayOf(1, 2, 3), double))
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseArrayComponentFunctionsAndDestructuring() {
    run {
        val values: Array<String?> = arrayOf<String?>("a", null, "c", "d", "e")
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            emptyArray<String?>().component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            arrayOf<String?>("a", "b", "c", "d").component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: IntArray = intArrayOf(1,2,3,4,5)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            IntArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            IntArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: LongArray = longArrayOf(1L,2L,3L,4L,5L)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            LongArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            LongArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: ShortArray = shortArrayOf(1,2,3,4,5)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            ShortArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            ShortArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: ByteArray = byteArrayOf(1,2,3,4,5)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            ByteArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            ByteArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: CharArray = charArrayOf('a','b','c','d','e')
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            CharArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            CharArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: BooleanArray = booleanArrayOf(true,false,true,false,true)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            BooleanArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            BooleanArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: FloatArray = floatArrayOf(1f,2f,3f,4f,5f)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            FloatArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            FloatArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: DoubleArray = doubleArrayOf(1.0,2.0,3.0,4.0,5.0)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            DoubleArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            DoubleArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: UIntArray = uintArrayOf(1u,2u,3u,4u,UInt.MAX_VALUE)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            UIntArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            UIntArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: ULongArray = ulongArrayOf(1uL,2uL,3uL,4uL,ULong.MAX_VALUE)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            ULongArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            ULongArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: UShortArray = ushortArrayOf(1u,2u,3u,4u,65535u)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            UShortArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            UShortArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
    run {
        val values: UByteArray = ubyteArrayOf(1u,2u,3u,4u,255u)
        val (a, b, c, d, e) = values
        println(a)
        println(values.component1())
        println(b)
        println(values.component2())
        println(c)
        println(values.component3())
        println(d)
        println(values.component4())
        println(e)
        println(values.component5())
        val (_, _, _, _, last) = values
        println(last)
        try {
            UByteArray(0).component1()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
        try {
            UByteArray(4).component5()
            println("missing exception")
        } catch (e: IndexOutOfBoundsException) {
            println("bounds")
        }
    }
}

private fun caseGenericArrayCastComponentCheck() {
    val strings = arrayOf("zzz")
    try {
        println((strings as Array<GenericArrayCastData>)[0].x)
    } catch (e: ClassCastException) {
        println("caught array cast")
    }

    val safe = strings as? Array<GenericArrayCastData>
    if (safe == null) println("safe cast rejected")

    val values = arrayOf(GenericArrayCastData("ok")) as Array<GenericArrayCastData>
    println(values[0].x)

    val emptyStrings = arrayOf<String>()
    try {
        val emptyValues = emptyStrings as Array<GenericArrayCastData>
        println(emptyValues.size)
    } catch (e: ClassCastException) {
        println("caught empty array cast")
    }
}

fun arrayBranch(values: Array<out Int>): Int = if (values.isEmpty()) 1 else 2
fun intArrayBranch(values: IntArray): Int = if (values.isEmpty()) 1 else 2
fun listBranch(values: List<Int>): Int = if (values.isEmpty()) 1 else 2
fun collectionBranch(values: Collection<Int>): Int = if (values.isEmpty()) 1 else 2

private fun caseArrayAndCollectionIsEmptyConditions() {
    println(arrayBranch(arrayOf(1)))
    println(arrayBranch(emptyArray<Int>()))
    println(intArrayBranch(intArrayOf(1)))
    println(intArrayBranch(intArrayOf()))
    println(listBranch(listOf(1)))
    println(listBranch(listOf()))
    println(collectionBranch(listOf(1)))
    println(collectionBranch(listOf()))
}

private fun caseByteArrayNegativeSize() {
    try {
        val a = ByteArray(-1) { 0 }
        println("no throw, size=${a.size}")
    } catch (e: NegativeArraySizeException) {
        println("threw: ${e.message}")
    }
}

private fun caseByteArrayNegativeSizeGenericCatch() {
    try {
        val a = ByteArray(-1) { 0 }
        println("no throw, size=${a.size}")
    } catch (e: Exception) {
        println("threw: ${e.message}")
    }
}

private fun caseSiblingArrayConstructorsNegativeSize() {
    try {
        IntArray(-2) { it }
        println("no throw")
    } catch (e: NegativeArraySizeException) {
        println("int: ${e.message}")
    }

    try {
        Array(-3) { "x" }
        println("no throw")
    } catch (e: NegativeArraySizeException) {
        println("generic: ${e.message}")
    }
}

private fun caseArrayOfNullsNegativeSize() {
    try {
        val a = arrayOfNulls<String>(-1)
        println("no throw, size=${a.size}")
    } catch (e: NegativeArraySizeException) {
        println("threw: ${e.message}")
    }
    println(arrayOfNulls<String>(0).size)
}

private fun caseStringToByteArrayNoArg() {
    val bytes = "abc".toByteArray()
    println(bytes.size)
    println(bytes[0])
    println(bytes[1])
    println(bytes[2])
}

private fun caseCollectionFlatMapRangeTransform() {
    val values = listOf(1, 2, 3)
    println(values.flatMap { 1..it })
    println(values.flatMap { it..it })
}

private fun caseCollectionFlatMapRangeElementType() {
    val result: List<Int> = listOf(1, 2, 3).flatMap { 1..it }
    println(result)
}

private fun caseCollectionFlatMapToRangeTransform() {
    val destination = mutableListOf<Int>()
    println(listOf(1, 2, 3).flatMapTo(destination) { 1..it })
    println(listOf(1, 2, 3).flatMapTo(mutableListOf<Int>()) { it..it })
}

private fun caseCollectionFlatMapIndexedRangeTransform() {
    println(listOf(1, 2, 3).flatMapIndexed { i, v -> v..(v + i) })
    println(listOf(1, 2, 3).flatMapIndexedTo(mutableListOf<Int>()) { i, v -> v..(v + i) })
}

fun printSlices(values: List<Int>) {
    println(values.slice(1..3))
    println(values.slice(listOf(3, 1, 3)))
}

private fun caseCharRangeJoinToStringOverloads() {
    println(('a'..'e').joinToString())
    println(('a'..'e').joinToString("-"))
    println(('a'..'e').joinToString(prefix = "<", postfix = ">") { it.uppercase() })
    val r = 'x'..'z'
    println(r.joinToString(separator = ""))
    val n: CharRange? = 'k'..'m'
    println(n?.joinToString("/"))
}

private fun caseIntRangeAndProgressionIterableMembers() {
    val r = 1..6
    val p = 1..10 step 3
    println(r.elementAt(2))
    println(p.elementAt(2))
    println(r.indexOf(4))
    println(p.indexOf(7))
    println(r.lastIndexOf(5))
    println(p.lastIndexOf(10))
    println(r.asIterable().toList())
    println(p.asSequence().toList())
    println(r.toSet())
    println(p.toMutableList())
    println(r.joinToString())
    println(p.joinToString("|"))
    println(r.maxOrNull())
    println(p.maxOrNull())
    println(r.sumOf { it * 2 })
    println(p.sumOf { it })
    println(r.zip(p))
    println(r.associateWith { it * it })
    println(p.partition { it % 2 == 0 })
    println(r.takeWhile { it < 4 })
    println(p.dropWhile { it < 5 })
    for (n in listOf(0, 1, 2, 5, 9, Int.MAX_VALUE)) {
        println((Int.MAX_VALUE - 4..Int.MAX_VALUE).drop(n))
        println((Int.MIN_VALUE..Int.MIN_VALUE + 4).drop(n))
        println((Int.MIN_VALUE + 4 downTo Int.MIN_VALUE step 2).drop(n))
        println((Int.MAX_VALUE downTo Int.MAX_VALUE - 4 step 2).drop(n))
        println((Int.MIN_VALUE..Int.MAX_VALUE step Int.MAX_VALUE).drop(n))
        println((Int.MAX_VALUE downTo Int.MIN_VALUE step Int.MAX_VALUE).drop(n))
        println((1..0).drop(n))
        println((1 downTo 2).drop(n))
        println((0 until 0).drop(n))
        println((1..9 step 3).drop(n))
    }
    try { (1..0).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { (1 downTo 2).drop(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    println(r.distinct())
    println(p.sortedDescending())
    println(r.flatMap { listOf(it, -it) })
    println(p.flatMap { sequenceOf(it, it) })
    println(r.intersect(p))
    println(r.union(p))
    println(r.subtract(p))
    println(p.withIndex().toList())
    println(r.shuffled(kotlin.random.Random(1)).size)
    println(r.average())
    println(p.average())
    println(r.count { it % 2 == 0 })
    println(p.count { it > 3 })
    println((0 until 4).sumOf { it.toLong() })
    println((5 downTo 1).takeWhile { it > 2 })
}

private fun caseCollectionSlice() {
    printSlices(listOf(10, 20, 30, 40, 50))
    println(listOf("a", "b", "c").slice(0..1))
    println(listOf("a", "b", "c").slice(listOf(2, 0)))
    println(byteArrayOf(1, 2, 3).slice(1..2))
    println(shortArrayOf(1, 2, 3).slice(listOf(2, 0)))
    println(intArrayOf(1, 2, 3).slice(2..1))
    println(longArrayOf(1L, 2L, 3L).elementAtOrNull(3))
    println(charArrayOf('a', 'b').random(Random(7)) in listOf('a', 'b'))
    println(booleanArrayOf(false, true).takeLast(1))
    println(floatArrayOf(-0.0f, 2f, Float.NaN).slice(0..1))
    println(doubleArrayOf(1.0, Double.NaN, 3.0).indexOfFirst { it.isNaN() })
    println(longArrayOf().randomOrNull(Random(7)))
}

private fun caseExplicitByteAndShortArrayElements() {
    val bytes = arrayOf<Byte>(1, 2, -128, +127)
    val shorts = arrayOf<Short>(1, 2, -32768, +32767)
    println(bytes.joinToString())
    println(shorts.joinToString())
    val byte: Any = bytes[0]
    val short: Any = shorts[0]
    println(byte is Byte)
    println(short is Short)
    println(byte is Int)
    println(short is Int)
    val positiveByte: Any = bytes[3]
    val positiveShort: Any = shorts[3]
    println(positiveByte is Byte)
    println(positiveShort is Short)
}

private fun casePrimitiveAutoboxingInArrayOf() {
    // Reported bug: arrayOf(...) stored raw elements instead of boxing them,
    // unlike listOf(...)/mutableListOf(...). Both construction (toString) and
    // indexed read-back (arr[i]) must see the concrete boxed type.
    val ints = arrayOf(1, 2, 3)
    println(ints.joinToString())
    println(ints[0])
    println(ints[1])
    println(ints[2])

    val chars = arrayOf('a', 'b', 'c')
    println(chars.joinToString())
    println(chars[1])

    // Boolean elements must render as true/false, not 0/1.
    val bools = arrayOf(true, false)
    println(bools.joinToString())
    println(bools[0])
    println(bools[1])

    // Double elements must render as their value, not the raw bit pattern.
    val doubles = arrayOf(1.5, 2.5)
    println(doubles.joinToString())
    println(doubles[0])
    println(doubles[1])

    // Specialized primitive array factories share arrayOf's "kk_array_of"
    // external link but must keep storing raw values, not boxed ones.
    val ia = intArrayOf(10, 20, 30)
    println(ia.joinToString())
    println(ia[1])

    // Mixed Array<Any> elements.
    val mixed = arrayOf<Any>(1, "two", 3.0, true)
    println(mixed.joinToString())
}

fun describe(x: Any?): String = when (x) {
    is Int -> "Int:$x"
    is Char -> "Char:$x"
    is Boolean -> "Boolean:$x"
    is Double -> "Double:$x"
    is String -> "String:$x"
    else -> "Other"
}

private fun caseIntArraySequenceObservesWrites() {
    val source = intArrayOf(1, Int.MIN_VALUE)
    val sequence: Sequence<Int> = source.asSequence()
    source[0] = 0
    val first = sequence.iterator()
    val second = sequence.iterator()
    println(first.next())
    println(second.next())
    source[0] = 4
    println(first.next())
    println(second.next())
    println(sequence.toList().joinToString())
    println(intArrayOf().asSequence().iterator().hasNext())
}

private fun caseSequenceArrayRangeTerminals() {
    println("sequence-empty=${emptySequence<Int>().toList()}")
    println("sequence-single=${sequenceOf(7).toList()}")
    println("array-empty=${emptyArray<Int>().toList()}")
    println("array-single=${arrayOf("x").toList()}")
    println("list-as-reversed=${listOf(1, 2, 3).asReversed()}")
    println("empty-list-as-reversed=${emptyList<Int>().asReversed()}")
    println("range-empty=${(3..1).toList()}")
    println("range-endpoints=${(Int.MIN_VALUE..Int.MIN_VALUE).toList()} ${(Int.MAX_VALUE..Int.MAX_VALUE).toList()}")
    println("range-reversed=${(1..3).reversed().toList()}")
    println("descending-reversed=${(3 downTo 1).reversed().toList()}")
    println("char-endpoints=${(Char.MAX_VALUE..Char.MAX_VALUE).toList()}")
    println("char-reversed=${('a'..'c').reversed().toList()}")
    println("ulong-range=${(1uL..3uL).toList()}")
    println("ulong-reversed=${(1uL..3uL).reversed().toList()}")
    println("ulong-endpoint=${(ULong.MAX_VALUE..ULong.MAX_VALUE).toList()}")
}

private class UnsignedArrayMaxSelectorKey(val score: Int, val label: String): Comparable<UnsignedArrayMaxSelectorKey> {
    override fun compareTo(other: UnsignedArrayMaxSelectorKey): Int = score.compareTo(other.score)
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayMaxSelectorNonlocal(values: UIntArray): String {
    values.maxOf { if (it > 5u) return "exit:$it"; it }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArraySelectorMaxOf() {
    println(ubyteArrayOf(0u, 128u, 255u).sum() == 383u)
    println(ubyteArrayOf(255u, 255u).sum().toLong() == 510L)
    println(ubyteArrayOf().sum() == 0u)
    println(ushortArrayOf(0u, 32768u, 65535u).sum() == 98303u)
    println(ushortArrayOf(65535u, 65535u).sum().toLong() == 131070L)
    println(ushortArrayOf().sum() == 0u)
    println(ubyteArrayOf(0u, 255u).maxOf { it })
    println(ushortArrayOf(0u, 65535u).maxOf { it })
    println(uintArrayOf(0u, UInt.MAX_VALUE).maxOf(selector = { it }))
    println(ulongArrayOf(0uL, ULong.MAX_VALUE, 1uL).maxOf { it })
    var order = ""
    val tie = uintArrayOf(2u, 3u, 4u).maxOf { order += ":$it"; UnsignedArrayMaxSelectorKey(2, it.toString()) }
    println("${tie.label}$order")
    val d: Double = ulongArrayOf(0uL, 1uL).maxOf { if (it == 0uL) Double.NaN else 2.0 }
    println(d.isNaN())
    val f: Float = ushortArrayOf(2u, 1u).maxOf { if (it == 1.toUShort()) Float.NaN else 2.0f }
    println(f.isNaN())
    val zeroD: Double = uintArrayOf(0u, 1u).maxOf { if (it == 0u) -0.0 else 0.0 }
    val zeroF: Float = ubyteArrayOf(1u, 0u).maxOf { if (it == 0.toUByte()) -0.0f else 0.0f }
    println(1.0 / zeroD)
    println(1.0f / zeroF)
    var visited = 0
    println(ulongArrayOf(42uL).maxOf { visited++; it.toString() })
    println(visited)
    try { uintArrayOf().maxOf { visited++; it } } catch (e: NoSuchElementException) { println("empty:$visited") }
    try { uintArrayOf(1u, 2u, 3u).maxOf { if (it == 2u) throw IllegalArgumentException("callback"); it } } catch (e: IllegalArgumentException) { println(e.message) }
    println(unsignedArrayMaxSelectorNonlocal(uintArrayOf(0u, 6u, 7u)))
}

private fun caseArrayOfElementIsCheck() {
    val values = arrayOf<Any>(1, 'a', true, 1.5, "s")
    println(describe(values[0]))
    println(describe(values[1]))
    println(describe(values[2]))
    println(describe(values[3]))
    println(describe(values[4]))
}

private fun caseArrayOfIndexedAssignBoxing() {
    // arr[i] = value must box a primitive value before storing it, matching
    // how arrayOf(...) boxes elements at construction — otherwise the array
    // ends up with a mix of boxed and raw elements and later reads/toString
    // calls misread the raw slot.
    val doubles = arrayOf(1.5, 2.5, 3.5)
    doubles[1] = 9.5
    println(doubles.joinToString())

    val bools = arrayOf(true, false, true)
    bools[0] = false
    println(bools.joinToString())

    val ints = arrayOf(1, 2, 3)
    ints[2] = 42
    println(ints.joinToString())
}

fun caseUnsignedProgressionAndGenericRead(): String {
    val values: Array<out Number> = arrayOf<Number>(1, 2L, 3.5)
    val progression = (1u..7u step 2)
    return values[(progression.last().toInt() % values.size)].toString()
}

// Preserves source regression ulong_progression_for_each.kt.
fun case_codegen_ulong_progression_for_each(): Int {
    var s = 0
    (5UL downTo 1UL).forEach { s = s * 10 + it.toInt() }
    return s
}

fun caseTestByteArrayForLoopIteration() {
    for (b in "HI".encodeToByteArray()) {
        println(b)
    }
}

fun caseTestIntArrayForLoopIteration() {
    for (x in intArrayOf(10, 20, 30)) {
        println(x)
    }
}

fun caseTestPrimitiveArrayForLoopBoxesFloatingPointUpcasts() {
    var anyDoubles = ""
    for (x: Any in doubleArrayOf(1.0, 2.0)) {
        anyDoubles += "$x;"
    }
    println(anyDoubles)

    var boxedDoubles = ""
    for (x: Any in arrayOf(9.0, 10.0)) {
        boxedDoubles += "$x;"
    }
    println(boxedDoubles)

    var anyFloats = ""
    for (x: Any in floatArrayOf(3.0f, 4.0f)) {
        anyFloats += "$x;"
    }
    println(anyFloats)

    for (x: Comparable<Double> in doubleArrayOf(5.0, 6.0)) {
        println(x.compareTo(5.5))
    }
    for (x: Comparable<Float> in floatArrayOf(7.0f, 8.0f)) {
        println(x.compareTo(7.5f))
    }
}

var xs: IntArray = intArrayOf(1, 2, 3)
    get() = field
    set(ys) {
        var sum = 0
        for (x in field) {
            sum = sum * 10 + x
            field = intArrayOf(4, 5, 6)
        }
        if (sum != 123) throw AssertionError("sum=$sum")
        field = ys
    }

fun caseTestArrayForLoopSnapshotsTopLevelBackingFieldBeforeBodyUpdatesIt() {
    xs = intArrayOf()
    if (xs.size != 0) throw AssertionError("xs.size=${xs.size}")
    println("OK")
}

fun caseTestObjectArrayForLoopIteration() {
    for (s in arrayOf("a", "b", "c")) {
        println(s)
    }
}

fun caseTestEmptyArrayForLoopDoesNotExecuteBody() {
    for (x in IntArray(0)) {
        println(x)
    }
    println("done")
}

fun caseTestArrayForLoopContinueAndBreak() {
    for (x in intArrayOf(1, 2, 3, 4, 5)) {
        if (x == 2) continue
        if (x == 4) break
        println(x)
    }
}

fun sumInts(values: IntArray): Int {
    var total = 0
    for (v in values) {
        total += v
    }
    return total
}

fun <T> firstOrNullOf(items: Array<T>): T? {
    for (item in items) {
        return item
    }
    return null
}

fun caseTestSizedInitializerPrimitiveFlavorAndNestedArrayForLoopIteration() {
    for (x in IntArray(4) { it * it }) {
        println(x)
    }
    for (x in longArrayOf(100L, 200L)) {
        println(x)
    }
    for (x in doubleArrayOf(1.5, 2.5)) {
        println(x)
    }
    for (x in floatArrayOf(1.5f, 2.5f)) {
        println(x)
    }
    for (x in booleanArrayOf(true, false)) {
        println(x)
    }
    for (x in charArrayOf('x', 'y')) {
        println(x)
    }
    for (x in shortArrayOf(7, 8)) {
        println(x)
    }
    for (inner in arrayOf(intArrayOf(1, 2), intArrayOf(3))) {
        for (v in inner) {
            println(v)
        }
    }
    println(sumInts(intArrayOf(1, 2, 3, 4)))
    println(firstOrNullOf(arrayOf("p", "q")))
}

private fun case_codegen_bytearray_initializer_indices() {
    val a = ByteArray(3) { it.toByte() }
    println(a.joinToString())
}

fun caseArrayFirstNotNullOf(): String {
    val found = arrayOf("x", "3").firstNotNullOf { it.toIntOrNull() }
    val missing = try {
        arrayOf<String?>("x", null).firstNotNullOf { it?.toIntOrNull() }.toString()
    } catch (e: NoSuchElementException) {
        e.message ?: "no message"
    }
    return "$found|$missing"
}

private fun caseMigratedArrayFirstAndLastZeroArgReturnEndpointsAndThrowWhenEmpty() {
    val arr = arrayOf(5, 10, 15)
    println(arr.first())
    println(arr.last())
    println(arr.firstOrNull())
    println(arr.lastOrNull())

    val empty = emptyArray<Int>()
    println(empty.firstOrNull())
    println(empty.lastOrNull())
    try {
        empty.first()
    } catch (e: NoSuchElementException) {
        println("first-empty: ${e.message}")
    }
    try {
        empty.last()
    } catch (e: NoSuchElementException) {
        println("last-empty: ${e.message}")
    }
}

private fun caseMigratedArrayFirstAndLastWithPredicateReturnMatchOrThrow() {
    val arr = arrayOf(5, 10, 15, 20)
    println(arr.first { it > 10 })
    println(arr.firstOrNull { it > 100 })
    println(arr.last { it < 20 })
    println(arr.lastOrNull { it > 100 })
    try {
        arr.first { it > 100 }
    } catch (e: NoSuchElementException) {
        println("first-pred: ${e.message}")
    }
    try {
        arr.last { it > 100 }
    } catch (e: NoSuchElementException) {
        println("last-pred: ${e.message}")
    }
}

private fun caseCharArrayConstructorsExecuteWithExpectedContents() {
    val sized = CharArray(3)
    println(sized.size)
    println(sized[0].code)

    val initialized = CharArray(3) { Char(it + 65) }
    println(initialized[0])
    println(initialized[2])
    println(CharArray(0) { 'x' }.size)
}

private fun casePrintlnCharArrayPrintsContents() {
    val r = CharArray(10) { 'x' }
    r[3] = '#'
    println(r)
    print(r)
    println()
    println(charArrayOf('a', 'b', 'c'))
    println(CharArray(0) { 'x' })
}

private class UnsignedComparatorSelectorOrder(val events: StringBuilder): Comparator<Any?> {
    override fun compare(a: Any?, b: Any?): Int {
        events.append(a).append(":").append(b).append(";")
        return (a?.toString() ?: "").length.compareTo((b?.toString() ?: "").length)
    }
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedComparatorSelectorNonlocal(values: UIntArray, comparator: Comparator<Any?>): String {
    values.maxOfWith(comparator) { if (it > 5u) return "exit:$it"; it.toString() }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayComparatorSelectorExtrema() {
    val trace = StringBuilder()
    val comparator = UnsignedComparatorSelectorOrder(trace)
    val ubyteValues = ubyteArrayOf(1u, 255u, 9u)
    println(ubyteValues.maxOfWith(comparator = comparator, selector = { it.toString() }))
    println(ubyteValues.minOfWith(comparator = comparator, selector = { it.toString() }))
    println(ubyteValues.maxOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ubyteValues.minOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ubyteArrayOf().maxOfWithOrNull(comparator) { it.toString() })
    println(ubyteArrayOf().minOfWithOrNull(comparator) { it.toString() })
    val ushortValues = ushortArrayOf(1u, 65535u, 9u)
    println(ushortValues.maxOfWith(comparator = comparator, selector = { it.toString() }))
    println(ushortValues.minOfWith(comparator = comparator, selector = { it.toString() }))
    println(ushortValues.maxOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ushortValues.minOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ushortArrayOf().maxOfWithOrNull(comparator) { it.toString() })
    println(ushortArrayOf().minOfWithOrNull(comparator) { it.toString() })
    val uintValues = uintArrayOf(1u, UInt.MAX_VALUE, 9u)
    println(uintValues.maxOfWith(comparator = comparator, selector = { it.toString() }))
    println(uintValues.minOfWith(comparator = comparator, selector = { it.toString() }))
    println(uintValues.maxOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(uintValues.minOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(uintArrayOf().maxOfWithOrNull(comparator) { it.toString() })
    println(uintArrayOf().minOfWithOrNull(comparator) { it.toString() })
    val ulongValues = ulongArrayOf(1uL, ULong.MAX_VALUE, 9uL)
    println(ulongValues.maxOfWith(comparator = comparator, selector = { it.toString() }))
    println(ulongValues.minOfWith(comparator = comparator, selector = { it.toString() }))
    println(ulongValues.maxOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ulongValues.minOfWithOrNull(comparator = comparator, selector = { it.toString() }))
    println(ulongArrayOf().maxOfWithOrNull(comparator) { it.toString() })
    println(ulongArrayOf().minOfWithOrNull(comparator) { it.toString() })
    println(trace)
    var visited = 0
    println(uintArrayOf(7u).minOfWith(comparator) { visited++; null as String? })
    println(visited)
    println(uintArrayOf().maxOfWithOrNull(comparator) { visited++; it.toString() })
    println(visited)
    try { uintArrayOf().maxOfWith(comparator) { visited++; it.toString() } } catch (e: NoSuchElementException) { println("max-empty:$visited") }
    try { uintArrayOf().minOfWith(comparator) { visited++; it.toString() } } catch (e: NoSuchElementException) { println("min-empty:$visited") }
    println(unsignedComparatorSelectorNonlocal(uintArrayOf(0u, 6u, 7u), comparator))
    try { uintArrayOf(1u, 2u).minOfWith(comparator) { if (it == 2u) throw IllegalArgumentException("selector"); it.toString() } } catch (e: IllegalArgumentException) { println(e.message) }
    val throwing = Comparator<String> { _, _ -> throw IllegalArgumentException("compare") }
    try { uintArrayOf(1u, 2u).maxOfWith(throwing) { it.toString() } } catch (e: IllegalArgumentException) { println(e.message) }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayCopyConversions() {
    println(byteArrayOf(1, -1, 0, 127, -128).toUByteArray().toList())
    println(shortArrayOf(1, -1, 32767, -32768).toUShortArray().toList())
    println(longArrayOf(1L, -1L).toULongArray().toList())
    println(ubyteArrayOf(255.toUByte(), 0.toUByte(), 128.toUByte()).toByteArray().toList())
    println(ushortArrayOf(65535.toUShort(), 0.toUShort()).toShortArray().toList())
    println(uintArrayOf(4294967295u, 0u, 2147483648u).toIntArray().toList())
    println(ulongArrayOf(18446744073709551615uL, 0uL).toLongArray().toList())
    println(arrayOf(1.toUByte(), 255.toUByte()).toUByteArray().toList())
    println(arrayOf(1.toUShort(), 65535.toUShort()).toUShortArray().toList())
    println(arrayOf(1uL, 18446744073709551615uL).toULongArray().toList())
    val uself = ubyteArrayOf(1.toUByte(), 255.toUByte())
    val uselfCopy = uself.toUByteArray()
    uself[0] = 9.toUByte()
    println(uselfCopy.toList())
    println(ulongArrayOf(1uL).toULongArray().toList())

    val src = byteArrayOf(5, -5)
    val dst = src.toUByteArray()
    src[0] = 9
    dst[1] = 7.toUByte()
    println(src.toList())
    println(dst.toList())

    val usrc = ubyteArrayOf(200.toUByte())
    val udst = usrc.toByteArray()
    usrc[0] = 1.toUByte()
    udst[0] = 100
    println(usrc.toList())
    println(udst.toList())
}

inline fun <reified T : Any> checkReified(a: Array<*>): Boolean = a.isArrayOf<T>()

fun viaWith(a: Array<*>): Boolean = with(a) { isArrayOf<Int>() }

private fun caseArrayIsArrayOfMatchesComponentAssignability() {
    val ints = arrayOf(1, 2)
    val strs = arrayOf("a", "b")
    val anys: Array<Any> = arrayOf<Any>(1, "x")
    println(ints.isArrayOf<Int>())
    println(ints.isArrayOf<String>())
    println(ints.isArrayOf<Number>())
    println(ints.isArrayOf<CharSequence>())
    println(ints.isArrayOf<Any>())
    println(strs.isArrayOf<String>())
    println(strs.isArrayOf<CharSequence>())
    println(anys.isArrayOf<Any>())
    println(anys.isArrayOf<Int>())
    println(viaWith(ints))
    println(viaWith(strs))
    val maybeInts: Array<Int>? = ints
    val noInts: Array<Int>? = null
    println(maybeInts?.isArrayOf<Int>())
    println(noInts?.isArrayOf<Int>())
    println(checkReified<Int>(ints))
    println(checkReified<String>(ints))
    val star: Array<*> = strs
    println(star.isArrayOf<CharSequence>())
    println(star.isArrayOf<Int>())
}

private fun caseListSumOfWithUnsignedSelectorExecutesThroughBundledKotlin() {
    val values = listOf(1, 2, 3)
    println(values.sumOf { it.toUInt() })
    println(values.sumOf { it.toULong() })
    println(emptyList<Int>().sumOf { it.toUInt() })
    println(listOf("a").sumOf { UInt.MAX_VALUE })
}

private fun caseListSumOnNonIntElementTypesExecutesThroughBundledKotlin() {
    println(listOf(1u, 2u, 3u).sum())
    println(listOf(1uL, 2uL, 3uL).sum())
    println(listOf(1L, 2L, 3L).sum())
    println(listOf(1.0, 2.0).sum())

    val emptyUInt: List<UInt> = listOf()
    println(emptyUInt.sum())

    val uintOverflow: List<UInt> = listOf(UInt.MAX_VALUE, 1u)
    println(uintOverflow.sum())
}

private fun caseEdgePrimitiveArrayZeroInit() {
    val ia = IntArray(4)
    println(ia.size)
    println(ia[0])
    println(ia[3])

    val la = LongArray(2)
    println(la.size)
    println(la[0])

    val ba = BooleanArray(3)
    println(ba.size)
    println(ba[0])
}

private fun caseEdgePrimitiveArraySizeZero() {
    val empty = IntArray(0)
    println(empty.size)

    val emptyLong = LongArray(0)
    println(emptyLong.size)

    val emptyBool = BooleanArray(0)
    println(emptyBool.size)
}

private fun caseEdgePrimitiveArrayFactoryVsZeroInit() {
    // init lambda: each element is index * 2
    val withLambda = IntArray(5) { it * 2 }
    println(withLambda[0])
    println(withLambda[2])
    println(withLambda[4])

    // zero-init: all elements are 0
    val zeroInit = IntArray(5)
    println(zeroInit[0])
    println(zeroInit[4])
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseSourceBackedPrimitiveArrayFactoryVarargs() {
    val none = doubleArrayOf()
    val single = doubleArrayOf(-1.5)
    val multiple = doubleArrayOf(1.25, -2.5)
    val spread = doubleArrayOf(*multiple)
    val mixed = doubleArrayOf(3.5, *multiple, 4.5)
    println(none.size)
    println(if (single.size == 1 && single[0] == -1.5) 1 else 0)
    println(if (multiple.size == 2 && multiple[0] == 1.25 && multiple[1] == -2.5) 1 else 0)
    multiple[0] = 9.0
    println(if (spread.size == 2 && spread[0] == 1.25 && spread[1] == -2.5) 1 else 0)
    println(if (mixed.size == 4 && mixed[0] == 3.5 && mixed[1] == 1.25 && mixed[2] == -2.5 && mixed[3] == 4.5) 1 else 0)

    val unsignedNone = uintArrayOf()
    val unsignedSingle = uintArrayOf(4294967295u)
    val unsignedMultiple = uintArrayOf(1u, 4294967294u)
    val unsignedSpread = uintArrayOf(*unsignedMultiple)
    val unsignedMixed = uintArrayOf(2u, *unsignedMultiple, 3u)
    println(unsignedNone.size)
    println(if (unsignedSingle.size == 1 && unsignedSingle[0] == 4294967295u) 1 else 0)
    println(if (unsignedMultiple.size == 2 && unsignedMultiple[0] == 1u && unsignedMultiple[1] == 4294967294u) 1 else 0)
    unsignedMultiple[0] = 7u
    println(if (unsignedSpread.size == 2 && unsignedSpread[0] == 1u && unsignedSpread[1] == 4294967294u) 1 else 0)
    println(if (unsignedMixed.size == 4 && unsignedMixed[0] == 2u && unsignedMixed[1] == 1u && unsignedMixed[2] == 4294967294u && unsignedMixed[3] == 3u) 1 else 0)
}

private fun caseEdgePrimitiveArrayMultipleTypes() {
    val shorts = shortArrayOf(10, 20, 30)
    println(shorts.size)
    println(shorts[1])

    val bytes = byteArrayOf(1, 2, 3)
    println(bytes.size)
    println(bytes[0])

    val doubles = doubleArrayOf(1.5, 2.5)
    println(doubles.size)
    println(doubles[0])

    val floats = floatArrayOf(3.0f, 4.0f)
    println(floats.size)
    println(floats[1])
}

private fun caseEdgeUIntArrayFactoryAndAccess() {
    val uints = uintArrayOf(1u, 2u, 3u)
    println(uints.size)
    println(uints[0])
    println(uints[2])

    val arr = UIntArray(3) { (it * 2).toUInt() }
    arr[1] = 9u
    val extra = uintArrayOf(4u, 5u)
    println(arr.size)
    println(arr[0])
    println(arr[1])
    println(arr[2])
    println(extra[0] + extra[1])
}

private fun caseEdgeUnsignedArraySizeToListCopyAndAsListView() {
    val ubytes = ubyteArrayOf(1.toUByte(), 2.toUByte())
    val ubyteCopy = ubytes.toList()
    val ubyteView = ubytes.asList()
    ubytes[0] = 9.toUByte()
    println(ubytes.size)
    println(ubyteCopy)
    println(ubyteView)

    val ushorts = ushortArrayOf(3.toUShort(), 4.toUShort())
    val ushortCopy = ushorts.toList()
    val ushortView = ushorts.asList()
    ushorts[0] = 8.toUShort()
    println(ushorts.size)
    println(ushortCopy)
    println(ushortView)

    val uints = uintArrayOf(5u, 6u)
    val uintCopy = uints.toList()
    val uintView = uints.asList()
    uints[0] = 7u
    println(uints.size)
    println(uintCopy)
    println(uintView)

    val ulongs = ulongArrayOf(10uL, 11uL)
    val ulongCopy = ulongs.toList()
    val ulongView = ulongs.asList()
    ulongs[0] = 12uL
    println(ulongs.size)
    println(ulongCopy)
    println(ulongView)

    val objects = arrayOf("a", "b")
    val objectCopy: List<String> = objects.toList()
    objects[0] = "z"
    println(objects.size)
    println(objectCopy)
}

private fun caseEdgeUnsignedPrimitiveArrayCopyOfRange() {
    println(ubyteArrayOf(1.toUByte(), 2.toUByte(), 3.toUByte()).copyOfRange(1, 3).toList())
    println(ushortArrayOf(10.toUShort(), 20.toUShort(), 30.toUShort()).copyOfRange(0, 2).toList())
    println(uintArrayOf(100u, 200u, 300u).copyOfRange(1, 3).toList())
    println(ulongArrayOf(1000uL, 2000uL, 3000uL).copyOfRange(0, 1).toList())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseArraySortReverseContracts() {
    val words: Array<out String> = arrayOf("b", "a", "c")
    val ascending: List<String> = words.sorted()
    println(ascending)
    println(words.sortedDescending())
    println(words.reversed())
    println(words.toList())
    words.sortDescending()
    println(words.toList())
    val range: Array<out String> = arrayOf("z", "c", "a", "b", "y")
    range.sort(1, 4)
    println(range.toList())
    range.sort(toIndex = 2)
    println(range.toList())
    range.sort(fromIndex = 3)
    println(range.toList())
    range.sort(2, 2)
    println(range.toList())
    val mutable = arrayOf("b", "a", "c")
    mutable.reverse()
    println(mutable.toList())
    println(arrayOf("bb", "a", "cc", "d").sortedBy { it.length })
    println(arrayOf("bb", "a", "cc", "d").sortedBy { if (it.length == 1) null else it.length })
    println(arrayOf("bb", "a", "cc", "d").sortedWith(compareBy { it.length }))
    println(arrayOf(3, 1, 2).sortedWith(compareBy { -it }))

    class SortedTraceValue(val id: Int, val rank: Int, val compareAction: (Int, Int) -> Unit) : Comparable<SortedTraceValue> {
        override fun compareTo(other: SortedTraceValue): Int {
            compareAction(id, other.id)
            return if (rank < other.rank) Int.MIN_VALUE else if (rank > other.rank) Int.MAX_VALUE else 0
        }
    }
    for (descending in listOf(false, true)) {
        for (count in listOf(0, 1, 2, 3)) {
            for (mode in listOf("normal", "tie", "mutate", "throw")) {
                val trace = mutableListOf<String>()
                var source = emptyArray<SortedTraceValue>()
                val action: (Int, Int) -> Unit = { left, right ->
                    trace.add("$left:$right")
                    if (mode == "throw") error("sorted-compare-stop")
                    if (mode == "mutate" && trace.size == 1 && count >= 3) {
                        source[1] = SortedTraceValue(99, if (descending) -10 else 10, { l, r -> trace.add("$l:$r") })
                    }
                }
                source = Array(count) { index ->
                    val rank = if (mode == "tie") 1 else if (descending) count - index else index
                    SortedTraceValue(index, rank, action)
                }
                try {
                    println("object-array-sorted:$descending:$count:$mode:${if (descending) source.isSortedDescending() else source.isSorted()}:$trace")
                } catch (e: IllegalStateException) {
                    println("object-array-sorted:$descending:$count:$mode:${e.message}:$trace")
                }
            }
        }
    }
    println(emptyArray<String>().sorted())
    println(emptyArray<String>().reversed())
    println(emptyArray<String?>().reversed() === emptyList<String?>())
    val objectSingleton = arrayOf<String?>(null)
    val singletonSnapshot: List<String?> = objectSingleton.reversed()
    objectSingleton[0] = "changed"
    println(singletonSnapshot)
    println(objectSingleton.toList())
    val objectSource = arrayOf<String?>("left", null, "right")
    val objectSnapshot: List<String?> = objectSource.reversed()
    objectSource[2] = "changed"
    println(objectSnapshot)
    println(objectSource.toList())
    val boxedLongs = arrayOf<Long?>(Long.MIN_VALUE, null, 0L)
    val boxedSnapshot: List<Long?> = boxedLongs.reversed()
    boxedLongs[0] = 7L
    println(boxedSnapshot)
    println(boxedLongs.toList())
    val singleton = arrayOf("x")
    singleton.reverse()
    singleton.sortDescending()
    println(singleton.toList())
    try { range.sort(3, 2) } catch (e: IllegalArgumentException) { println("invalid range") }
    try { range.sort(-1, 2) } catch (e: IndexOutOfBoundsException) { println("negative index") }
    try { range.sort(0, 6) } catch (e: IndexOutOfBoundsException) { println("large index") }
    val ints = intArrayOf(3, 1, 2)
    val intsReversed: List<Int> = ints.reversed()
    println(intsReversed)
    println(ints.toList())
    val intsSorted: List<Int> = ints.sortedDescending()
    println(intsSorted)
    ints.reverse()
    println(ints.toList())
    val longs = longArrayOf(3L, 1L, 2L)
    val longsReversed: List<Long> = longs.reversed()
    println(longsReversed)
    println(longs.toList())
    val longsSorted: List<Long> = longs.sortedDescending()
    println(longsSorted)
    longs.reverse()
    println(longs.toList())
    val shorts = shortArrayOf(3, 1, 2)
    val shortsReversed: List<Short> = shorts.reversed()
    println(shortsReversed)
    println(shorts.toList())
    val shortsSorted: List<Short> = shorts.sortedDescending()
    println(shortsSorted)
    shorts.reverse()
    println(shorts.toList())
    val bytes = byteArrayOf(3, 1, 2)
    val bytesReversed: List<Byte> = bytes.reversed()
    println(bytesReversed)
    println(bytes.toList())
    val bytesSorted: List<Byte> = bytes.sortedDescending()
    println(bytesSorted)
    bytes.reverse()
    println(bytes.toList())
    val chars = charArrayOf('c', 'a', 'b')
    val charsReversed: List<Char> = chars.reversed()
    println(charsReversed)
    println(chars.toList())
    val charsSorted: List<Char> = chars.sortedDescending()
    println(charsSorted)
    chars.reverse()
    println(chars.toList())
    val doubles = doubleArrayOf(3.0, 1.0, 2.0)
    val doublesReversed: List<Double> = doubles.reversed()
    println(doublesReversed)
    println(doubles.toList())
    val doublesSorted: List<Double> = doubles.sortedDescending()
    println(doublesSorted)
    doubles.reverse()
    println(doubles.toList())
    val floats = floatArrayOf(3.0f, 1.0f, 2.0f)
    val floatsReversed: List<Float> = floats.reversed()
    println(floatsReversed)
    println(floats.toList())
    val floatsSorted: List<Float> = floats.sortedDescending()
    println(floatsSorted)
    floats.reverse()
    println(floats.toList())
    val booleans = booleanArrayOf(true, false, false)
    val booleansReversed: List<Boolean> = booleans.reversed()
    println(booleansReversed)
    println(booleans.toList())
    booleans.reverse()
    println(booleans.toList())
    val ubytes = ubyteArrayOf(3u, 1u, 2u)
    val ubytesReversed: List<UByte> = ubytes.reversed()
    println(ubytesReversed)
    println(ubytes.toList())
    val ubytesSorted: List<UByte> = ubytes.sortedDescending()
    println(ubytesSorted)
    ubytes.reverse()
    println(ubytes.toList())
    val ushorts = ushortArrayOf(3u, 1u, 2u)
    val ushortsReversed: List<UShort> = ushorts.reversed()
    println(ushortsReversed)
    println(ushorts.toList())
    val ushortsSorted: List<UShort> = ushorts.sortedDescending()
    println(ushortsSorted)
    ushorts.reverse()
    println(ushorts.toList())
    val uints = uintArrayOf(3u, 1u, 2u)
    val uintsReversed: List<UInt> = uints.reversed()
    println(uintsReversed)
    println(uints.toList())
    val uintsSorted: List<UInt> = uints.sortedDescending()
    println(uintsSorted)
    uints.reverse()
    println(uints.toList())
    val ulongs = ulongArrayOf(3uL, 1uL, 2uL)
    val ulongsReversed: List<ULong> = ulongs.reversed()
    println(ulongsReversed)
    println(ulongs.toList())
    val ulongsSorted: List<ULong> = ulongs.sortedDescending()
    println(ulongsSorted)
    ulongs.reverse()
    println(ulongs.toList())
    val empty = intArrayOf()
    empty.reverse()
    println(empty.reversed())
    println(empty.sortedDescending())
    val one = booleanArrayOf(true)
    one.reverse()
    println(one.reversed())
}

private fun caseEdgeArrayReversedArrayOverloads() {
    println(arrayOf("a", "b", "c").reversedArray().toList())
    println(intArrayOf(1, 2, 3, 4).reversedArray().toList())
    println(uintArrayOf(10u, 20u, 30u).reversedArray().toList())
    println(booleanArrayOf(true, false, false).reversedArray().toList())
    println(emptyArray<String>().reversedArray().toList())
}

private fun caseEdgeArrayInPlaceSortingAndDestructuring() {
    val a = intArrayOf(3, 1, 2)
    a.sortDescending()
    println(a.toList())
    val b = intArrayOf(3, 1, 2)
    b.sort(1, 3)
    println(b.toList())
    val c: Array<out String> = arrayOf("b", "a")
    c.sort()
    println(c.toList())
    val (x, y, z) = intArrayOf(1, 2, 3)
    println("$x$y$z")
    b.sort(toIndex = 2)
    println(b.toList())
    b.sortDescending(0, 2)
    println(b.toList())
}

fun caseKuu3055JavaUtilArrays() {
    println(Arrays.asList("a", "b"))
    println(Arrays.asList(1, 2))

    val integers = intArrayOf(4, 2, 6)
    Arrays.fill(integers, 1, 2, 5)
    println(Arrays.toString(integers))
    println(Arrays.binarySearch(intArrayOf(1, 3, 5), 3))
    println(Arrays.binarySearch(intArrayOf(1, 3, 5), 4))
    println(Arrays.equals(intArrayOf(1, 2), intArrayOf(1, 2)))
    println(Arrays.hashCode(intArrayOf(1, 2)))
    println(Arrays.toString(Arrays.copyOf(integers, 5)))
    println(Arrays.toString(Arrays.copyOfRange(integers, 1, 5)))

    val names = arrayOf("b", "a")
    Arrays.fill(names, 1, 2, "c")
    println(Arrays.toString(names))
    println(Arrays.equals(names, arrayOf("b", "c")))
    println(Arrays.binarySearch(arrayOf("a", "b", "c"), "b"))
    println(Arrays.toString(Arrays.copyOfRange(names, 1, 4)))

    val words = arrayOf("c", "a", "b")
    Arrays.sort(words)
    println(Arrays.toString(words))
    Arrays.parallelSort(integers)
    println(Arrays.toString(integers))
    val decimals = doubleArrayOf(Double.NaN, 0.0, -0.0, 2.0)
    Arrays.sort(decimals)
    println(Arrays.toString(decimals))

    val nested = arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))
    println(Arrays.deepToString(nested))
    println(Arrays.deepEquals(nested, arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))))
    println(Arrays.deepHashCode(nested) == Arrays.deepHashCode(arrayOf<Any>(arrayOf(1, 2), intArrayOf(3, 4))))
    println(Arrays.mismatch(intArrayOf(1, 2), intArrayOf(1, 3)))
    println(Arrays.mismatch(doubleArrayOf(Double.NaN), doubleArrayOf(Double.NaN)))
    println(Arrays.toString(null as IntArray?))
    println(Arrays.equals(null as IntArray?, null))
}

private fun caseEdgeArraySortedArrayOverloads() {
    println(arrayOf("c", "a", "b").sortedArray().toList())
    println(intArrayOf(4, 1, 3, 2).sortedArray().toList())
    println(uintArrayOf(30u, 10u, 20u).sortedArray().toList())
}

private fun caseEdgeArraySortedArrayDescendingOverloads() {
    println(arrayOf("c", "a", "b").sortedArrayDescending().toList())
    println(intArrayOf(4, 1, 3, 2).sortedArrayDescending().toList())
    println(uintArrayOf(30u, 10u, 20u).sortedArrayDescending().toList())
}

private fun caseEdgeArrayCopyIntoOverloads() {
    val words = arrayOf("a", "b", "c", "d")
    val wordDestination = arrayOf("x", "y", "z", "w", "q")
    words.copyInto(wordDestination, destinationOffset = 1, startIndex = 1, endIndex = 3)
    println(wordDestination.toList())

    val defaultDestination = arrayOf(0, 0, 0)
    arrayOf(1, 2, 3).copyInto(defaultDestination)
    println(defaultDestination.toList())

    val intDestination = intArrayOf(9, 9, 9, 9, 9)
    intArrayOf(1, 2, 3, 4).copyInto(intDestination, destinationOffset = 2, startIndex = 1, endIndex = 4)
    println(intDestination.toList())

    val uintDestination = uintArrayOf(0u, 0u, 0u)
    uintArrayOf(10u, 20u, 30u).copyInto(uintDestination)
    println(uintDestination.toList())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseEdgeArrayEdgeCases() {
    val empty = emptyArray<Int>()
    println(empty.size)

    val single = arrayOf(7)
    println(single[0])

    val many = arrayOf(1, 2, 3)
    println(many[0])
    println(many[1])
    println(many[2])

    val ints = intArrayOf(4, 5, 6)
    println(ints[1])

    val stringArray = arrayOf("a", "c", "e", "g")
    println(stringArray.binarySearch("c"))
    println(stringArray.binarySearch("d", 1))
    println(stringArray.binarySearch("g", 1, 4))

    println(ints.binarySearch(5))
    println(ints.binarySearch(7, 1))
    println(ints.binarySearch(6, 1, 3))

    val uintArray = uintArrayOf(10u, 20u, 30u, 40u)
    println(uintArray.binarySearch(30u))
    println(uintArray.binarySearch(15u, 1))
    println(uintArray.binarySearch(40u, 1, 4))

    val ulongArray = ulongArrayOf(10uL, 20uL, 30uL, 40uL)
    println(ulongArray.binarySearch(30uL))
    println(ulongArray.binarySearch(15uL, 1))
    println(ulongArray.binarySearch(40uL, 1, 4))

    val boxed: Array<Any> = arrayOf<Any>(1, "two", 3)
    println(boxed[1])

    try {
        println(many[10])
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-get")
    }

    try {
        many[10] = 99
        println("unexpected-set")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("oob-set")
    }
}

private fun caseEdgeArrayBinarySearchComparator() {
    val values = arrayOf(1, 3, 4, 9)
    val comparator = naturalOrder<Int>()
    println(values.binarySearch(9, comparator))
    println(values.binarySearch(1, comparator, fromIndex = 1))
    println(values.binarySearch(4, comparator, toIndex = 2))
    println(values.binarySearch(4, comparator, 0, 4))
    println(values.binarySearch(5, comparator, 1, 3))
}

private fun caseEdgeArrayCopyOfRangeBoundary() {
    val nums = arrayOf(1, 2, 3, 4, 5)

    val slice = nums.copyOfRange(1, 4)
    println(slice.size)
    println(slice[0])
    println(slice[2])

    try {
        nums.copyOfRange(3, 1)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("fromIndex-gt-toIndex")
    }

    try {
        nums.copyOfRange(-1, 2)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("negative-fromIndex")
    }

    try {
        nums.copyOfRange(0, 10)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("toIndex-out-of-bounds")
    }
}

class EdgeArrayCloneShallowAndKindsCloneBox(var value: Int)
fun <T> duplicate(values: Array<T>): Array<T> = values.clone()
private fun caseEdgeArrayCloneShallowAndKinds() {
    val original = arrayOf(EdgeArrayCloneShallowAndKindsCloneBox(7))
    val cloned: Array<EdgeArrayCloneShallowAndKindsCloneBox> = duplicate(original)
    cloned[0].value = 9
    println(original[0].value)
    cloned[0] = EdgeArrayCloneShallowAndKindsCloneBox(11)
    println(original[0].value)
    println(cloned[0].value)

    val ints = intArrayOf(1, 2, 3)
    val clonedInts: IntArray = ints.clone()
    clonedInts[0] = 99
    println(ints.toList())
    println(clonedInts.toList())

    val copied = ints.copyOf()
    copied[1] = 88
    println(ints.toList())
    println(copied.toList())
}

private object FloatArrayDisplayTypes {
    data class Arrays(val d: DoubleArray, val f: FloatArray)
    data class NullableArrays(val d: DoubleArray?, val f: FloatArray?)
}
fun render(value: Any?): String = value.toString()
// KUU-1937: UIntArray views retain signed storage but render unsigned elements.
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUIntArrayViewSignedPrint() {
    val view = intArrayOf(-1, 4).asUIntArray()
    println("view=${view.joinToString()}")
    println("elem=${view[0]}")
    println("elemToInt=${view[0].toInt()}")
    println("elemPlus=${view[0] + 0u}")
    val copied = intArrayOf(-1, 4).toUIntArray()
    println("copy=${copied.joinToString()}")
    println("copyElem=${copied[0]}")

    val signed = intArrayOf(-1, -2147483648, 0, 2147483647)
    val unsigned = signed.asUIntArray()
    println(unsigned.joinToString())
    println(unsigned.joinToString(";") { it.toString() })
    println(unsigned[0])
    println(unsigned[1].toString())
    val erased: Any = unsigned[0]
    val nullable: UInt? = unsigned[1]
    println(erased)
    println(nullable)
    println(listOf(unsigned[0], unsigned[1]))
    println(unsigned.toList())
    println(unsigned[0].hashCode())
    println(unsigned[1].hashCode())
    signed[0] = -2
    println(unsigned[0].toString())
    unsigned[1] = 7u
    println(signed.joinToString())
    println(unsigned.joinToString())
    println(longArrayOf(-1L).asULongArray().joinToString())
}

@OptIn(kotlin.ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayToString() {
    val ulong = ulongArrayOf(0uL, 9223372036854775808uL, ULong.MAX_VALUE)
    val uint = uintArrayOf(0u, 2147483648u, UInt.MAX_VALUE)
    val ubyte = ubyteArrayOf(0u, 128u.toUByte(), UByte.MAX_VALUE)
    val ushort = ushortArrayOf(0u, 32768u.toUShort(), UShort.MAX_VALUE)

    println(ulongArrayOf().toString())
    println(ulong)
    println(ulong.toString())
    println(uint)
    println(uint.toString())
    println(ubyte)
    println(ubyte.toString())
    println(ushort)
    println(ushort.toString())
    println(render(ulong))
    println(render(uint))
    println(render(ubyte))
    println(render(ushort))
}

private fun caseEdgeFloatingPointArrayToString() {
    val d = doubleArrayOf(1.0, 2.5, -0.5)
    val f = floatArrayOf(1.0f, 2.5f)
    val dId = d.toString()
    val fId = f.toString()
    println(dId.startsWith("[D@"))
    println(fId.startsWith("[F@"))
    println(d.toString() == dId)
    println(f.toString() == fId)
    println("$d $f" == "$dId $fId")
    println(render(d) == dId)
    println(render(f) == fId)
    println(listOf(d, f).toString() == "[$dId, $fId]")
    println(setOf(d).toString() == "[$dId]")
    println(mapOf("f" to f).toString() == "{f=$fId}")
    println(arrayOf<Any>(d, f).contentToString() == "[$dId, $fId]")
    println(FloatArrayDisplayTypes.Arrays(d, f).toString())
    println(FloatArrayDisplayTypes.Arrays(d, f))
    println(FloatArrayDisplayTypes.NullableArrays(d, f))
    println(FloatArrayDisplayTypes.NullableArrays(null, null))
    println(render(null))
}

private object ArrayPropertyDisplayTypes {
    data class Arrays(val ints: IntArray, val strings: Array<String>)
    data class NullableArrays(val ints: IntArray?, val strings: Array<String>?)
}
private fun caseEdgeDataClassArrayPropertyToString() {
    val value = ArrayPropertyDisplayTypes.Arrays(intArrayOf(1, 2), arrayOf("x"))
    println(value.toString())
    println(value)
    println(ArrayPropertyDisplayTypes.NullableArrays(null, null))
    println(ArrayPropertyDisplayTypes.Arrays(intArrayOf(1, 2), arrayOf("x")) == value)
}

private fun observeCopyOfInitNegative(label: String, block: () -> Unit) {
    try {
        block()
        println("$label:no-throw")
    } catch (e: Throwable) {
        println("$label:${e::class.simpleName}:${e.message}")
    }
}

@OptIn(ExperimentalStdlibApi::class, ExperimentalUnsignedTypes::class)
private fun caseCopyOfInitNegativeSizes() {
    var calls = 0
    observeCopyOfInitNegative("object") { arrayOf("a").copyOf(-1) { calls++; "tail" } }
    observeCopyOfInitNegative("byte") { byteArrayOf(1).copyOf(-1) { calls++; 1.toByte() } }
    observeCopyOfInitNegative("short") { shortArrayOf(1).copyOf(-1) { calls++; 1.toShort() } }
    observeCopyOfInitNegative("int") { intArrayOf(1).copyOf(-1) { calls++; 1 } }
    observeCopyOfInitNegative("long") { longArrayOf(1L).copyOf(-1) { calls++; 1L } }
    observeCopyOfInitNegative("float") { floatArrayOf(1f).copyOf(-1) { calls++; 1f } }
    observeCopyOfInitNegative("double") { doubleArrayOf(1.0).copyOf(-1) { calls++; 1.0 } }
    observeCopyOfInitNegative("boolean") { booleanArrayOf(true).copyOf(-1) { calls++; true } }
    observeCopyOfInitNegative("char") { charArrayOf('a').copyOf(-1) { calls++; 'z' } }
    observeCopyOfInitNegative("ubyte") { ubyteArrayOf(1.toUByte()).copyOf(-1) { calls++; 1.toUByte() } }
    observeCopyOfInitNegative("ushort") { ushortArrayOf(1.toUShort()).copyOf(-1) { calls++; 1.toUShort() } }
    observeCopyOfInitNegative("uint") { uintArrayOf(1u).copyOf(-1) { calls++; 1u } }
    observeCopyOfInitNegative("ulong") { ulongArrayOf(1uL).copyOf(-1) { calls++; 1uL } }
    println("negative-init-calls=$calls")
    val trace = mutableListOf<Int>()
    println(arrayOf("a").copyOf(3) { index -> trace.add(index); "n$index" }.toList())
    println(trace)
    println(intArrayOf(1).copyOf(0) { calls++; 99 }.size)
    println("empty-init-calls=$calls")
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseEdgeArrayCopyContractBoundariesAndOverlap() {
    caseCopyOfInitNegativeSizes()
    val values = arrayOf(1, 2, 3)
    println(values.copyOf(2).toList())
    println(values.copyOf(5).toList())
    println(values.copyOf(5) { index -> index * 10 }.toList())
    println(values.copyOfRange(1, 3).toList())

    val overlap = intArrayOf(1, 2, 3, 4)
    overlap.copyInto(overlap, destinationOffset = 1, startIndex = 0, endIndex = 3)
    println(overlap.toList())
    println(overlap.copyInto(overlap, 0, 1, 4).toList())
    val intDest = IntArray(2)
    println(overlap.copyInto(intDest, 0, 1, 3) === intDest)
    println(intDest.toList())

    val bytesOverlap = byteArrayOf(Byte.MIN_VALUE, -1, 0, Byte.MAX_VALUE)
    println(bytesOverlap.copyInto(bytesOverlap, 1, 0, 3).toList())
    println(bytesOverlap.copyInto(bytesOverlap, 0, 1, 4).toList())
    val byteDest = ByteArray(2)
    println(bytesOverlap.copyInto(byteDest, 0, 1, 3) === byteDest)
    println(byteDest.toList())

    val shortsOverlap = shortArrayOf(Short.MIN_VALUE, -1, 0, Short.MAX_VALUE)
    println(shortsOverlap.copyInto(shortsOverlap, 1, 0, 3).toList())
    println(shortsOverlap.copyInto(shortsOverlap, 0, 1, 4).toList())
    val shortDest = ShortArray(2)
    println(shortsOverlap.copyInto(shortDest, 0, 1, 3) === shortDest)
    println(shortDest.toList())

    val charsOverlap = charArrayOf('A', '\uD800', '\uDC00', '\u0000')
    println(charsOverlap.copyInto(charsOverlap, 1, 0, 3).map { it.code })
    println(charsOverlap.copyInto(charsOverlap, 0, 1, 4).map { it.code })
    val charDest = CharArray(2)
    println(charsOverlap.copyInto(charDest, 0, 1, 3) === charDest)
    println(charDest.map { it.code })
    println(charsOverlap.copyInto(charDest, 2, 4, 4) === charDest)

    try {
        values.copyOf(-1)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("copyOf-negative")
    }
    try {
        intArrayOf(1, 2).copyOf(-1)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("primitive-copyOf-negative")
    }
    try {
        values.copyOfRange(2, 1)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("copyOfRange-reversed")
    }
    try {
        values.copyInto(arrayOf(0, 0), destinationOffset = 0, startIndex = 0, endIndex = 3)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("copyInto-destination-too-small")
    }
    try {
        values.copyInto(arrayOf(0, 0, 0), startIndex = -1)
        println("no-throw")
    } catch (e: Throwable) {
        println("${e::class.simpleName}")
        println("copyInto-negative-start")
    }
}

private fun caseEdgeArraySortedArrayWith() {
    val numbers = arrayOf(3, 1, 2)
    println(numbers.sortedArrayWith(naturalOrder()).toList())
    println(numbers.sortedArrayWith(reverseOrder()).toList())
    println(numbers.sortedArrayWith { a, b -> b - a }.toList())

    val words = arrayOf("bbb", "a", "cc")
    println(words.sortedArrayWith(compareBy<String> { it.length }).toList())
}

private fun readonlyArraySortedCopy() {
    val input = arrayOf("zz", "b", "a", "yyy")
    val projected: Array<out String> = input
    val comparator: Comparator<CharSequence> = compareBy { it.length }
    val result: Array<out String> = projected.sortedArrayWith(comparator)
    println(result.toList())
    println(input.toList())
    val empty = emptyArray<String>()
    println(empty.sortedArrayWith(comparator) === empty)
    val ascending: Array<String> = input.sortedArray()
    val descending: Array<String> = input.sortedArrayDescending()
    println(ascending.toList())
    println(descending.toList())
}

private fun caseEdgeArrayOfNulls() {
    val values: Array<String?> = arrayOfNulls<String>(3)
    val first: String? = values[0]
    println(values.size)
    println(first == null)
}

private fun caseEdgeArrayFirstNotNullOfOrNull() {
    val result: String? = arrayOf(1, 2, 3).firstNotNullOfOrNull { if (it > 1) "hit" else null }
    println(result)
    val missing: String? = arrayOf(1, 3, 5).firstNotNullOfOrNull { if (it % 2 == 0) "even" else null }
    println(missing)
}

private fun caseEdgeArrayOfBoxesPrimitives() {
    val values: Array<Any> = arrayOf(1, "two", 3)
    println(values.asSequence().filterIsInstance<Int>().toList())
    println(values.asSequence().filterIsInstance<String>().toList())

    val mixed: Array<Any> = arrayOf(1.5, "x", 2.5, 7L, true)
    println(mixed.asSequence().filterIsInstance<Double>().toList())
    println(mixed.asSequence().filterIsInstance<Long>().toList())
    println(mixed.asSequence().filterIsInstance<Boolean>().toList())
}

private fun caseArraySequenceObservesArrayChanges() {
    val values = arrayOf(1, 2)
    val projected: Array<out Int> = values
    val sequence: Sequence<Int> = projected.asSequence()
    values[0] = 8
    val first = sequence.iterator()
    val second = sequence.iterator()
    println(first.next())
    println(second.next())
    values[1] = 9
    println(first.next())
    println(second.next())
    println(sequence.toList().joinToString())
    val empty: Array<out Int> = arrayOf()
    println(empty.asSequence().iterator().hasNext())
}

private fun caseArrayUnzipKeepsOrderAndNullableEntries() {
    val pairs = arrayOf<Pair<Int, String?>>(Pair(3, "a"), Pair(1, null), Pair(3, "b"))
    val projected: Array<out Pair<Int, String?>> = pairs
    val separated: Pair<List<Int>, List<String?>> = projected.unzip()
    pairs[0] = Pair(9, "replacement")
    println(separated.first)
    println(separated.second)
    println(emptyArray<Pair<Int, String?>>().unzip())
}

private fun findEmptySpace(counts: Set<Int>): IntArray =
    IntArray(counts.max() + 1)
        .scanIndexed(if (0 in counts) 0 else 1) { index, acc, _ ->
            acc + if (index !in counts) 1 else 0
        }
        .toIntArray()

private fun casePrimitiveArrayScanIndexedDay11() {
    println(intArrayOf(0,0,0).scanIndexed(1){index,acc,_-> acc+index}.joinToString())

    println(findEmptySpace(setOf(0, 2)).joinToString())
    println(findEmptySpace(setOf(1, 2)).joinToString())

    val empty = intArrayOf().scanIndexed(7) { index, acc, value -> acc + index + value }
    println(empty.joinToString())

    val strings = intArrayOf(4, -1, 3).scanIndexed("seed") { index, acc, value ->
        "$acc|$index:$value"
    }
    println(strings.joinToString(";"))
}

private fun caseEdgeArrayMapFilter() {
    val nums = arrayOf(1, 2, 3, 4, 5)

    nums.map { it * 2 }.forEach { println(it) }

    nums.filter { it % 2 == 0 }.forEach { println(it) }

    println(nums.filter { it > 10 }.isEmpty())
}

private fun caseEdgeArrayForEach() {
    val nums = arrayOf(10, 20, 30)
    nums.forEach { println(it) }
    val empty = emptyArray<Int>()
    empty.forEach { println("unreachable") }
    println("done")
}

private fun caseEdgeArrayFoldReduce() {
    val nums = arrayOf(1, 2, 3, 4, 5)

    val sum = nums.fold(0) { acc, v -> acc + v }
    println(sum)

    val product = nums.reduce { a, b -> a * b }
    println(product)

    val concat = arrayOf("a", "b", "c").fold("") { acc, v -> acc + v }
    println(concat)
}

private fun caseEdgeArrayFind() {
    val nums = arrayOf(1, 2, 3, 4, 5)

    val found = nums.find { it > 3 }
    println(found != null)
    println(found)

    val notFound = nums.find { it > 10 }
    println(notFound == null)

    val lastEven = nums.findLast { it % 2 == 0 }
    println(lastEven)
}

private fun caseEdgeArrayAnyAllNone() {
    val nums = arrayOf(1, 2, 3, 4, 5)

    println(nums.any { it > 4 })
    println(nums.any { it > 10 })

    println(nums.all { it > 0 })
    println(nums.all { it > 3 })

    println(nums.none { it < 0 })
    println(nums.none { it > 0 })

    println(nums.count { it % 2 == 0 })
    println(nums.count { it > 10 })
}

// KUU-2068: KotlinPoet's annotation-default comparison needs this JVM facade.

fun same(left: Any?, right: Any?): Boolean = Objects.deepEquals(left, right)
fun same(left: Array<Any?>, right: Array<Any?>): Boolean = left.contentDeepEquals(right)

class Value(val number: Int) {
    override fun equals(other: Any?): Boolean = other is Value && number == other.number
    override fun hashCode(): Int = number
}

class ThrowingEquality {
    override fun equals(other: Any?): Boolean = throw IllegalStateException("equals")
    override fun hashCode(): Int = 0
}

fun caseKuu2068JavaObjectsDeepEquals() {
    println(same(null, null))
    println(same(null, "x"))
    println(same("x", null))
    println(same("equal", "equal"))
    println(same(1, 1))
    println(same(1, 1L))
    println(same(Value(7), Value(7)))
    println(same(Value(7), Value(8)))
    println(JavaObjects.deepEquals(null, null))
    println(java.util.Objects.deepEquals(null, null))

    val left = arrayOf<Any?>(Value(7), arrayOf<Any?>(intArrayOf(1, 2), null), "end")
    val equal = arrayOf<Any?>(Value(7), arrayOf<Any?>(intArrayOf(1, 2), null), "end")
    val different = arrayOf<Any?>(Value(7), arrayOf<Any?>(intArrayOf(1, 3), null), "end")
    println(Objects.deepEquals(left, equal))
    println(Objects.deepEquals(left, different))
    println(Objects.deepEquals(left, left))
    println(left.contentDeepEquals(equal))
    println(left.contentDeepEquals(different))
    println(same(left, equal))
    println(same(emptyArray<Any?>(), emptyArray<String>()))
    println(same(arrayOf("x"), arrayOf<Any?>("x")))
    println(same(arrayOf("x"), arrayOf("x", "y")))
    println(same(intArrayOf(1), longArrayOf(1L)))
    println(same(intArrayOf(1), arrayOf(1)))
    println(same(arrayOf(1), intArrayOf(1)))
    println(same(intArrayOf(1), null))
    println(same(null, intArrayOf(1)))

    val primitives: Array<Any> = arrayOf(
        byteArrayOf(1, -2), shortArrayOf(1, -2), intArrayOf(1, -2), longArrayOf(1L, -2L),
        charArrayOf('a', 'b'), booleanArrayOf(true, false),
        floatArrayOf(Float.NaN, -0.0f), doubleArrayOf(Double.NaN, -0.0)
    )
    val copies: Array<Any> = arrayOf(
        byteArrayOf(1, -2), shortArrayOf(1, -2), intArrayOf(1, -2), longArrayOf(1L, -2L),
        charArrayOf('a', 'b'), booleanArrayOf(true, false),
        floatArrayOf(Float.NaN, -0.0f), doubleArrayOf(Double.NaN, -0.0)
    )
    val changed: Array<Any> = arrayOf(
        byteArrayOf(1, 2), shortArrayOf(1, 2), intArrayOf(1, 2), longArrayOf(1L, 2L),
        charArrayOf('a', 'c'), booleanArrayOf(true, true),
        floatArrayOf(Float.NaN, 0.0f), doubleArrayOf(Double.NaN, 0.0)
    )
    for (index in primitives.indices) {
        println(same(primitives[index], copies[index]))
        println(same(primitives[index], changed[index]))
    }
    println(same(arrayOf<Any>(intArrayOf(1)), arrayOf<Any>(longArrayOf(1L))))
    println(same(floatArrayOf(Float.fromBits(0x7fc00001)), floatArrayOf(Float.fromBits(0x7fc00002))))
    println(same(doubleArrayOf(Double.fromBits(0x7ff8000000000001L)), doubleArrayOf(Double.fromBits(0x7ff8000000000002L))))
    println(same(Float.fromBits(0x7fc00001), Float.fromBits(0x7fc00002)))
    println(same(Double.fromBits(0x7ff8000000000001L), Double.fromBits(0x7ff8000000000002L)))
    println(same(-0.0f, 0.0f))
    println(same(-0.0, 0.0))
    println(same(Float.NaN, Double.NaN))
    val throwing = ThrowingEquality()
    println(same(throwing, throwing))
    println(same(throwing, null))
    println(Objects.deepEquals(arrayOf<Any?>(null), arrayOf<Any?>(throwing)))
    try {
        same(throwing, ThrowingEquality())
        println("not thrown")
    } catch (failure: IllegalStateException) {
        println(failure.message)
    }
    try {
        Objects.deepEquals(arrayOf<Any?>(throwing), arrayOf<Any?>(null))
        println("not thrown")
    } catch (failure: IllegalStateException) {
        println("nested: " + failure.message)
    }
}

private fun caseEdgeUnsignedArrayViewsDeep() {
    println(arrayOf(byteArrayOf(-56, 1).asUByteArray()).contentDeepToString())
    println(arrayOf(ubyteArrayOf(200u).asByteArray()).contentDeepToString())
    val bytes = byteArrayOf(-56, 1)
    val view = bytes.asUByteArray()
    println(arrayOf(view).contentDeepEquals(arrayOf(ubyteArrayOf(200u, 1u))))
    bytes[0] = 42
    view[1] = 255u.toUByte()
    println(arrayOf<Any>(bytes, view).contentDeepToString())
}

private fun caseEdgeFloatingPointArrayToStringSpecialValues() {
    val d = doubleArrayOf(0.0, -0.0, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, Double.MIN_VALUE)
    val f = floatArrayOf(0.0f, -0.0f, Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY, Float.MIN_VALUE)
    println(d.toString().startsWith("[D@"))
    println(f.toString().startsWith("[F@"))
    println(d.copyOf().toString().startsWith("[D@"))
    println(f.copyOf().toString().startsWith("[F@"))
    println(DoubleArray(2).toString().startsWith("[D@"))
    println(FloatArray(2).toString().startsWith("[F@"))
    println(DoubleArray(2) { it + 0.5 }.contentToString())
    println(FloatArray(2) { it.toFloat() + 0.5f }.contentToString())
    println(doubleArrayOf().contentToString())
    println(floatArrayOf().contentToString())
    d[0] = 2.5
    f[0] = 1.5f
    println(d.contentToString())
    println(f.contentToString())
}

private fun caseEdgeArraySliceArrayOverloads() {
    val words = arrayOf("a", "b", "c", "d")
    println(words.sliceArray(1..2).toList())
    println(words.sliceArray(listOf(3, 0)).toList())
    println(intArrayOf(1, 2, 3, 4).sliceArray(1..3).toList())
    println(uintArrayOf(10u, 20u, 30u).sliceArray(listOf(2, 0)).toList())
    println(booleanArrayOf(true, false, false).sliceArray(0..1).toList())
}

private fun caseEdgeSignedArrayViewConversionsFromUnsignedArrays() {
    val ubytes = ubyteArrayOf(1.toUByte(), 2.toUByte(), 3.toUByte())
    val bytes = ubytes.asByteArray()
    ubytes[1] = 9.toUByte()
    println(bytes.toList())

    val ushorts = ushortArrayOf(10.toUShort(), 20.toUShort())
    println(ushorts.asShortArray().toList())

    val uints = uintArrayOf(100u, 200u)
    println(uints.asIntArray().toList())

    val ulongs = ulongArrayOf(1000uL, 2000uL)
    println(ulongs.asLongArray().toList())
}

private fun caseEdgeUnsignedArrayViewConversions() {
    val bytes = byteArrayOf(1, 2, 3)
    val ubytes = bytes.asUByteArray()
    bytes[1] = 9
    println(ubytes.toList())

    val shorts = shortArrayOf(10, 20)
    println(shorts.asUShortArray().toList())

    val ints = intArrayOf(100, 200)
    println(ints.asUIntArray().toList())

    val longs = longArrayOf(1000L, 2000L)
    println(longs.asULongArray().toList())
}

private fun caseEdgeULongArrayConstructorSemantics() {
    val empty = ULongArray(0)
    println("empty=${empty.size}")

    val zeroInitialized = ULongArray(3)
    println("zero=${zeroInitialized.toList()}")

    try {
        ULongArray(-1)
        println("negative=NO_THROW")
    } catch (e: NegativeArraySizeException) {
        println("NegativeArraySizeException")
        println("negative=NegativeArraySizeException")
    }

    val signed = longArrayOf(1L, -1L, Long.MIN_VALUE)
    val view = signed.asULongArray()
    println("viewBits=${view[0].toLong()},${view[1].toLong()}")
    println("minBitPattern=${view[2].toLong() == Long.MIN_VALUE}")
    signed[1] = 99L
    println("viewAfterWrite=${view[1]}")
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedGetOrElseNonLocalReturn(values: ULongArray): ULong {
    values.getOrElse(index = -3, defaultValue = { return 1uL shl 63 })
    return 0uL
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayGetOrElse() {
    val bytes = ubyteArrayOf(255.toUByte())
    val shorts = ushortArrayOf(65535.toUShort())
    val ints = uintArrayOf(UInt.MAX_VALUE)
    val longs = ulongArrayOf(ULong.MAX_VALUE)
    var seen = ""
    println(bytes.getOrElse(index = 0, defaultValue = { seen += "unused"; 0.toUByte() }))
    println(shorts.getOrElse(index = 0, defaultValue = { seen += "unused"; 0.toUShort() }))
    println(ints.getOrElse(index = 0, defaultValue = { seen += "unused"; 0u }))
    println(longs.getOrElse(index = 0, defaultValue = { seen += "unused"; 0uL }))
    println(bytes.getOrElse(index = -1, defaultValue = { seen += "${it},"; 8.toUByte() }))
    println(shorts.getOrElse(index = 1, defaultValue = { seen += "${it},"; 9.toUShort() }))
    println(ints.getOrElse(index = Int.MIN_VALUE, defaultValue = { seen += "${it},"; 12u }))
    println(ulongArrayOf().getOrElse(index = Int.MAX_VALUE, defaultValue = { seen += it; ULong.MAX_VALUE }))
    println(seen)
    println(unsignedGetOrElseNonLocalReturn(longs))
}

private fun caseEdgeUnsignedCollectionToPrimitiveArrayConversions() {
    val ubytes = listOf(1.toUByte(), 255.toUByte()).toUByteArray()
    println(ubytes.size)
    println(ubytes[0])
    println(ubytes[1])

    val ushorts = listOf(1.toUShort(), 65535.toUShort()).toUShortArray()
    println(ushorts.size)
    println(ushorts[1])

    val uints = listOf(1u, 4000000000u).toUIntArray()
    println(uints.size)
    println(uints[1])

    val ulongs = listOf(1uL, 4000000000uL).toULongArray()
    println(ulongs.size)
    println(ulongs[1])
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseEdgePrimitiveArrayFill() {
    val arr = IntArray(4)
    println(arr[0])
    arr.fill(7)
    println(arr[0])
    println(arr[3])

    val bools = BooleanArray(3)
    println(bools[0])
    bools.fill(true)
    println(bools[0])
    println(bools[2])

    val bytes = ubyteArrayOf(0u, 1u, 2u, 3u)
    val shorts = ushortArrayOf(0u, 1u, 2u, 3u)
    val ints = uintArrayOf(0u, 1u, 2u, 3u)
    val longs = ulongArrayOf(0uL, 1uL, 2uL, 3uL)
    bytes.fill(UByte.MAX_VALUE, 1, 3)
    shorts.fill(UShort.MAX_VALUE, 1, 3)
    ints.fill(UInt.MAX_VALUE, 1, 3)
    longs.fill(ULong.MAX_VALUE, 1, 3)
    println(bytes.toList())
    println(shorts.toList())
    println(ints.toList())
    println(longs.toList())
    longs.fill(0uL, 2, 2)
    println(longs.toList())
    try { bytes.fill(9u, 3, 2); println("reversed-range: accepted") }
    catch (e: IllegalArgumentException) { println("reversed-range: rejected") }
    try { shorts.fill(9u, -1, 2); println("negative: accepted") }
    catch (e: IndexOutOfBoundsException) { println("negative: rejected") }
    try { ints.fill(9u, 1, 5); println("past-end: accepted") }
    catch (e: IndexOutOfBoundsException) { println("past-end: rejected") }
    println(bytes.toList())
    println(shorts.toList())
    println(ints.toList())
}

private fun caseEdgePrimitiveArrayCopyOf() {
    val original = intArrayOf(1, 2, 3)
    val copy = original.copyOf()
    println(copy[0])
    println(copy[2])

    // Verify copy independence: modifying copy does not affect original
    copy[0] = 99
    println(original[0])
    println(copy[0])
}

private class ThrowingObjectArrayElement(val failure: IllegalStateException) {
    var calls = 0
    override fun equals(other: Any?): Boolean {
        calls++
        throw failure
    }
    override fun hashCode(): Int = 0
}

private fun caseObjectArrayEqualityThrows() {
    val failure = IllegalStateException("original element equals")
    val a = ThrowingObjectArrayElement(failure)
    val b = ThrowingObjectArrayElement(failure)
    val left = arrayOf<Any?>(1, a)
    val right = arrayOf<Any?>(1, b)
    val same = arrayOf<Any?>(1, a)
    val nullRight = arrayOf<Any?>(1, null)
    val earlierMismatch = arrayOf<Any?>(2, b)

    try { println(left.contentEquals(right)) }
    catch (caught: IllegalStateException) { println("content:${caught === failure}:${a.calls}") }
    println(left.contentEquals(same))
    println(left.contentEquals(earlierMismatch))
    try { println(left.contentEquals(nullRight)) }
    catch (caught: IllegalStateException) { println("right-null:${caught === failure}:${a.calls}") }
    println(nullRight.contentEquals(left))

    try { println(Arrays.equals(left, right)) }
    catch (caught: IllegalStateException) { println("arrays-equals:${caught === failure}:${a.calls}") }
    println(Arrays.equals(left, same))
    println(Arrays.mismatch(left, same))
    println(Arrays.mismatch(left, earlierMismatch))
    println(Arrays.mismatch(arrayOf<Any?>(1), left))
    try { println(Arrays.mismatch(left, right)) }
    catch (caught: IllegalStateException) { println("mismatch:${caught === failure}:${a.calls}") }
    try { println(Arrays.mismatch(left, nullRight)) }
    catch (caught: IllegalStateException) { println("mismatch-null:${caught === failure}:${a.calls}") }
    println(Arrays.mismatch(nullRight, left))

    println(Objects.equals(a, a))
    println(Objects.equals(null, a))
    try { println(Objects.equals(a, b)) }
    catch (caught: IllegalStateException) { println("objects-equals:${caught === failure}:${a.calls}") }
    println(Objects.deepEquals(a, a))
    println(Objects.deepEquals(null, a))
    try { println(Objects.deepEquals(a, b)) }
    catch (caught: IllegalStateException) { println("objects-deep-equals:${caught === failure}:${a.calls}") }
    try { println(Objects.deepEquals(left, nullRight)) }
    catch (caught: IllegalStateException) { println("objects-deep-null:${caught === failure}:${a.calls}") }
    println(b.calls)
    println(intArrayOf(1, 2).contentEquals(intArrayOf(1, 2)))
    println(Arrays.mismatch(intArrayOf(1, 2), intArrayOf(1, 3)))
}

private fun caseEdgeBoxedIntArrayContentEquals() {
    val a = arrayOf(1, 2, 3)
    val b = arrayOf(1, 2, 3)
    val c = arrayOf(1, 2, 4)
    println(a.contentEquals(b))
    println(a.contentEquals(c))

    val empty1 = emptyArray<Int>()
    val empty2 = emptyArray<Int>()
    println(empty1.contentEquals(empty2))
}

private fun caseEdgePrimitiveArrayToListRoundTrip() {
    val ints = intArrayOf(10, 20, 30)
    val list = ints.toList()
    println(list.size)
    println(list[0])
    println(list[2])

    val longs = longArrayOf(100L, 200L)
    val longList = longs.toList()
    println(longList.size)
    println(longList[1])
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedIndexedActionReturn(values: UIntArray): UInt {
    values.onEachIndexed { index, value -> if (index == 1) return value }
    return 0u
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayOnEachIndexed() {
    val bytes = ubyteArrayOf(255.toUByte())
    val shorts = ushortArrayOf(65535.toUShort())
    val ints = uintArrayOf(UInt.MAX_VALUE, 69u)
    val longs = ulongArrayOf(1uL shl 63, ULong.MAX_VALUE)
    val byteResult = bytes.onEachIndexed(action = { index, value -> println("$index:$value") })
    val shortResult = shorts.onEachIndexed { index, value -> println("$index:$value") }
    val intResult = ints.onEachIndexed { index, value -> println("$index:$value") }
    val longResult = longs.onEachIndexed { index, value ->
        println("$index:$value")
        if (index == 0) longs[1] = 2uL
    }
    byteResult[0] = 1.toUByte()
    shortResult[0] = 2.toUShort()
    intResult[0] = 3u
    longResult[0] = ULong.MAX_VALUE
    println("${bytes[0]},${shorts[0]},${ints[0]},${longs[0]}")
    println(unsignedIndexedActionReturn(ints))
    println(uintArrayOf().onEachIndexed { _, _ -> println("unexpected") }.size)
}

private fun caseEdgeUnsignedPrimitiveArrayAsListView() {
    val uints = uintArrayOf(100u, 200u, 300u)
    val uintView = uints.asList()
    println(uintView.size)
    println(uintView[1])
    uints[1] = 900u
    println(uintView[1])
}

private fun caseEdgeUnsignedPrimitiveArrayToTypedArray() {
    val ubytes = ubyteArrayOf()
    val ubyteTyped = ubytes.toTypedArray()

    val ushorts = ushortArrayOf()
    val ushortTyped = ushorts.toTypedArray()

    val uints = uintArrayOf(100u, 200u)
    val uintTyped = uints.toTypedArray()
    println(uintTyped[1])
    uintTyped[1] = 900u
    println(uints[1])
    println(uintTyped[1])

    val ulongs = ulongArrayOf(1000uL, 2000uL)
    val ulongTyped = ulongs.toTypedArray()
    println(ulongTyped[0])
    ulongTyped[0] = 9000uL
    println(ulongs[0])
    println(ulongTyped[0])
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedOnEachReturn(values: ULongArray): ULong {
    values.onEach { if (it > 0uL) return it }
    return 0uL
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedSelectorSumNonlocal(values: ULongArray): String {
    values.sumOf { if (it > 5uL) return "exit:$it"; it }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArraySelectorSum() {
    val a = ubyteArrayOf(255u, 1u)
    val b = ushortArrayOf(65535u, 2u)
    val c = ulongArrayOf(ULong.MAX_VALUE, 2uL)
    println(a.sumOf(selector = { it.toInt() }))
    println(a.sumOf { it.toLong() })
    println(a.sumOf { it.toDouble() }.toRawBits())
    println(a.sumOf { it.toUInt() })
    println(a.sumOf { it.toULong() })
    println(b.sumOf { it.toInt() })
    println(b.sumOf { it.toLong() })
    println(b.sumOf { it.toDouble() }.toRawBits())
    println(b.sumOf { it.toUInt() })
    println(b.sumOf { it.toULong() })
    println(c.sumOf { it.toInt() })
    println(c.sumOf { it.toLong() })
    println(c.sumOf { it.toDouble() }.toRawBits())
    println(c.sumOf { it.toUInt() })
    println(c.sumOf { it })
    println(ubyteArrayOf(1u, 2u).sumOf { if (it == 1.toUByte()) Int.MAX_VALUE else 1 })
    println(ubyteArrayOf(1u, 2u).sumOf { if (it == 1.toUByte()) Long.MAX_VALUE else 1L })
    println(ushortArrayOf(1u, 2u).sumOf { if (it == 1.toUShort()) UInt.MAX_VALUE else 1u })
    println(ulongArrayOf(1uL, 2uL).sumOf { if (it == 1uL) Double.NaN else 1.0 }.isNaN())
    var order = ""
    println(ubyteArrayOf(1u, 2u, 3u).sumOf { order += ":$it"; it.toInt() })
    println(order)
    var visited = 0
    println(ulongArrayOf().sumOf { visited++; it })
    println(visited)
    try { b.sumOf { if (it == 2.toUShort()) throw IllegalArgumentException("callback"); it.toInt() } } catch(e: IllegalArgumentException) { println(e.message) }
    println(unsignedSelectorSumNonlocal(ulongArrayOf(0uL, 6uL, 7uL)))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayGroupByTo() {
    println("[unsigned_array_group_by_to]")
    val b = ubyteArrayOf(255u, 2u, 255u)
    val s = ushortArrayOf(65535u, 2u, 65535u)
    val i = uintArrayOf(UInt.MAX_VALUE, 2u, UInt.MAX_VALUE)
    val l = ulongArrayOf(ULong.MAX_VALUE, 2uL, ULong.MAX_VALUE)
    val bd = linkedMapOf<Int, MutableList<UByte>>(1 to mutableListOf<UByte>(1u))
    println(b.groupByTo(bd) { it.toInt() % 2 } === bd)
    println(bd)
    println(s.groupByTo(mutableMapOf<Int, MutableList<UShort>>()) { it.toInt() % 2 })
    println(i.groupByTo(mutableMapOf<Int, MutableList<UInt>>()) { it.toInt() and 1 })
    println(l.groupByTo(mutableMapOf<Int, MutableList<ULong>>()) { it.toInt() and 1 })
    println(b.groupByTo(mutableMapOf<Int, MutableList<String>>(), { it.toInt() % 2 }) { it.toString() })
    println(s.groupByTo(mutableMapOf<Int, MutableList<String>>(), { it.toInt() % 2 }) { it.toString() })
    println(i.groupByTo(mutableMapOf<Int, MutableList<String>>(), { it.toInt() and 1 }) { it.toString() })
    println(l.groupByTo(mutableMapOf<Int, MutableList<String>>(), { it.toInt() and 1 }) { it.toString() })
    val empty = mutableMapOf<Int, MutableList<String>>()
    println(uintArrayOf().groupByTo(empty, { error("key") }) { error("value") } === empty)
    var trace = ""
    val out = mutableMapOf<Int, MutableList<Int>>()
    try {
        uintArrayOf(1u,2u,3u).groupByTo(out, { trace += "k$it;"; it.toInt() }) {
            trace += "v$it:" + out.containsKey(it.toInt()) + ";"
            if (it == 2u) error("value")
            it.toInt()
        }
    } catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    println(out)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayReverseRange() {
    println("[unsigned_array_reverse_range]")
    val a = ubyteArrayOf(1u, 255u, 3u, 2u, 0u)
    val b = ushortArrayOf(1u, 65535u, 3u, 2u, 0u)
    val c = uintArrayOf(1u, UInt.MAX_VALUE, 3u, 2u, 0u)
    val d = ulongArrayOf(1u, ULong.MAX_VALUE, 3u, 2u, 0u)
    a.reverse(fromIndex = 1, toIndex = 4)
    b.reverse(1, 4)
    c.reverse(1, 4)
    d.reverse(1, 4)
    println(a.toList()); println(b.toList()); println(c.toList()); println(d.toList())
    a.reverse(0, 0); b.reverse(5, 5); c.reverse(2, 3); d.reverse(1, 2)
    println(a.toList()); println(b.toList()); println(c.toList()); println(d.toList())
    a.reverse(0,5); b.reverse(0,5); c.reverse(0,5); d.reverse(0,5)
    println(a.toList()); println(b.toList()); println(c.toList()); println(d.toList())
    try { a.reverse(-1,-2) } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { b.reverse(8,6) } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { c.reverse(4,2) } catch (e: IllegalArgumentException) { println(e.message) }
    try { d.reverse(0,6) } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { ubyteArrayOf().reverse(0,-1) } catch (e: IllegalArgumentException) { println(e.message) }
    ulongArrayOf().reverse(0,0)
    println(a.toList()); println(b.toList()); println(c.toList()); println(d.toList())
}

private class UnsignedShuffleRandom : Random() {
    var trace = ""
    override fun nextBits(bitCount: Int): Int = error("unexpected nextBits")
    override fun nextInt(until: Int): Int {
        trace += "$until;"
        return 0
    }
}

private fun caseUnsignedArrayShuffle() {
    println("[unsigned_array_shuffle]")
    val r = UnsignedShuffleRandom()
    val a = ubyteArrayOf(255u, 2u, 3u)
    val b = ushortArrayOf(65535u, 2u, 3u)
    val c = uintArrayOf(UInt.MAX_VALUE, 2u, 3u)
    val d = ulongArrayOf(ULong.MAX_VALUE, 2u, 3u)
    a.shuffle(r); b.shuffle(r); c.shuffle(r); d.shuffle(r)
    println(a.toList()); println(b.toList()); println(c.toList()); println(d.toList())
    println(r.trace)
    ubyteArrayOf().shuffle(r); ushortArrayOf(1u).shuffle(r)
    uintArrayOf().shuffle(r); ulongArrayOf(1uL).shuffle(r)
    println(r.trace)
    val aa = ubyteArrayOf(255u, 2u, 3u)
    val bb = ushortArrayOf(65535u, 2u, 3u)
    val cc = uintArrayOf(UInt.MAX_VALUE, 2u, 3u)
    val dd = ulongArrayOf(ULong.MAX_VALUE, 2u, 3u)
    aa.shuffle(); bb.shuffle(); cc.shuffle(); dd.shuffle()
    println(aa.sorted()); println(bb.sorted()); println(cc.sorted()); println(dd.sorted())
}

private fun unsignedInlineUByteAll(): String {
    ubyteArrayOf(255u, 2u).all { it -> return "UByte:all:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteAny(): String {
    ubyteArrayOf(255u, 2u).any { it -> return "UByte:any:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteCount(): String {
    ubyteArrayOf(255u, 2u).count { it -> return "UByte:count:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFilter(): String {
    ubyteArrayOf(255u, 2u).filter { it -> return "UByte:filter:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFilterIndexed(): String {
    ubyteArrayOf(255u, 2u).filterIndexed { index, element -> return "UByte:filterIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteFilterNot(): String {
    ubyteArrayOf(255u, 2u).filterNot { it -> return "UByte:filterNot:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFind(): String {
    ubyteArrayOf(255u, 2u).find { it -> return "UByte:find:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFindLast(): String {
    ubyteArrayOf(255u, 2u).findLast { it -> return "UByte:findLast:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFirst(): String {
    ubyteArrayOf(255u, 2u).first { it -> return "UByte:first:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFirstOrNull(): String {
    ubyteArrayOf(255u, 2u).firstOrNull { it -> return "UByte:firstOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFlatMap(): String {
    ubyteArrayOf(255u, 2u).flatMap<String> { it -> return "UByte:flatMap:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteFold(): String {
    ubyteArrayOf(255u, 2u).fold("seed") { acc, element -> return "UByte:fold:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteFoldIndexed(): String {
    ubyteArrayOf(255u, 2u).foldIndexed("seed") { index, acc, element -> return "UByte:foldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteLast(): String {
    ubyteArrayOf(255u, 2u).last { it -> return "UByte:last:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteLastOrNull(): String {
    ubyteArrayOf(255u, 2u).lastOrNull { it -> return "UByte:lastOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteMapIndexed(): String {
    ubyteArrayOf(255u, 2u).mapIndexed<String> { index, element -> return "UByte:mapIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteNone(): String {
    ubyteArrayOf(255u, 2u).none { it -> return "UByte:none:$it" }
    return "fell-through"
}

private fun unsignedInlineUByteReduce(): String {
    ubyteArrayOf(255u, 2u).reduce { acc, element -> return "UByte:reduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteReduceIndexed(): String {
    ubyteArrayOf(255u, 2u).reduceIndexed { index, acc, element -> return "UByte:reduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteReduceIndexedOrNull(): String {
    ubyteArrayOf(255u, 2u).reduceIndexedOrNull { index, acc, element -> return "UByte:reduceIndexedOrNull:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteReduceOrNull(): String {
    ubyteArrayOf(255u, 2u).reduceOrNull { acc, element -> return "UByte:reduceOrNull:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteRunningFold(): String {
    ubyteArrayOf(255u, 2u).runningFold("seed") { acc, element -> return "UByte:runningFold:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteRunningFoldIndexed(): String {
    ubyteArrayOf(255u, 2u).runningFoldIndexed("seed") { index, acc, element -> return "UByte:runningFoldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteRunningReduce(): String {
    ubyteArrayOf(255u, 2u).runningReduce { acc, element -> return "UByte:runningReduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteRunningReduceIndexed(): String {
    ubyteArrayOf(255u, 2u).runningReduceIndexed { index, acc, element -> return "UByte:runningReduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteScan(): String {
    ubyteArrayOf(255u, 2u).scan("seed") { acc, element -> return "UByte:scan:$element" }
    return "fell-through"
}

private fun unsignedInlineUByteScanIndexed(): String {
    ubyteArrayOf(255u, 2u).scanIndexed("seed") { index, acc, element -> return "UByte:scanIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortAll(): String {
    ushortArrayOf(65535u, 2u).all { it -> return "UShort:all:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortAny(): String {
    ushortArrayOf(65535u, 2u).any { it -> return "UShort:any:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortCount(): String {
    ushortArrayOf(65535u, 2u).count { it -> return "UShort:count:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFilter(): String {
    ushortArrayOf(65535u, 2u).filter { it -> return "UShort:filter:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFilterIndexed(): String {
    ushortArrayOf(65535u, 2u).filterIndexed { index, element -> return "UShort:filterIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortFilterNot(): String {
    ushortArrayOf(65535u, 2u).filterNot { it -> return "UShort:filterNot:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFind(): String {
    ushortArrayOf(65535u, 2u).find { it -> return "UShort:find:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFindLast(): String {
    ushortArrayOf(65535u, 2u).findLast { it -> return "UShort:findLast:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFirst(): String {
    ushortArrayOf(65535u, 2u).first { it -> return "UShort:first:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFirstOrNull(): String {
    ushortArrayOf(65535u, 2u).firstOrNull { it -> return "UShort:firstOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFlatMap(): String {
    ushortArrayOf(65535u, 2u).flatMap<String> { it -> return "UShort:flatMap:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortFold(): String {
    ushortArrayOf(65535u, 2u).fold("seed") { acc, element -> return "UShort:fold:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortFoldIndexed(): String {
    ushortArrayOf(65535u, 2u).foldIndexed("seed") { index, acc, element -> return "UShort:foldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortLast(): String {
    ushortArrayOf(65535u, 2u).last { it -> return "UShort:last:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortLastOrNull(): String {
    ushortArrayOf(65535u, 2u).lastOrNull { it -> return "UShort:lastOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortMapIndexed(): String {
    ushortArrayOf(65535u, 2u).mapIndexed<String> { index, element -> return "UShort:mapIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortNone(): String {
    ushortArrayOf(65535u, 2u).none { it -> return "UShort:none:$it" }
    return "fell-through"
}

private fun unsignedInlineUShortReduce(): String {
    ushortArrayOf(65535u, 2u).reduce { acc, element -> return "UShort:reduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortReduceIndexed(): String {
    ushortArrayOf(65535u, 2u).reduceIndexed { index, acc, element -> return "UShort:reduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortReduceIndexedOrNull(): String {
    ushortArrayOf(65535u, 2u).reduceIndexedOrNull { index, acc, element -> return "UShort:reduceIndexedOrNull:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortReduceOrNull(): String {
    ushortArrayOf(65535u, 2u).reduceOrNull { acc, element -> return "UShort:reduceOrNull:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortRunningFold(): String {
    ushortArrayOf(65535u, 2u).runningFold("seed") { acc, element -> return "UShort:runningFold:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortRunningFoldIndexed(): String {
    ushortArrayOf(65535u, 2u).runningFoldIndexed("seed") { index, acc, element -> return "UShort:runningFoldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortRunningReduce(): String {
    ushortArrayOf(65535u, 2u).runningReduce { acc, element -> return "UShort:runningReduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortRunningReduceIndexed(): String {
    ushortArrayOf(65535u, 2u).runningReduceIndexed { index, acc, element -> return "UShort:runningReduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortScan(): String {
    ushortArrayOf(65535u, 2u).scan("seed") { acc, element -> return "UShort:scan:$element" }
    return "fell-through"
}

private fun unsignedInlineUShortScanIndexed(): String {
    ushortArrayOf(65535u, 2u).scanIndexed("seed") { index, acc, element -> return "UShort:scanIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntAll(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).all { it -> return "UInt:all:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntAny(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).any { it -> return "UInt:any:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntCount(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).count { it -> return "UInt:count:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFilter(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).filter { it -> return "UInt:filter:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFilterIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).filterIndexed { index, element -> return "UInt:filterIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntFilterNot(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).filterNot { it -> return "UInt:filterNot:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFind(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).find { it -> return "UInt:find:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFindLast(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).findLast { it -> return "UInt:findLast:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFirst(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).first { it -> return "UInt:first:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFirstOrNull(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).firstOrNull { it -> return "UInt:firstOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFlatMap(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).flatMap<String> { it -> return "UInt:flatMap:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntFold(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).fold("seed") { acc, element -> return "UInt:fold:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntFoldIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).foldIndexed("seed") { index, acc, element -> return "UInt:foldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntLast(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).last { it -> return "UInt:last:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntLastOrNull(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).lastOrNull { it -> return "UInt:lastOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntMapIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).mapIndexed<String> { index, element -> return "UInt:mapIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntNone(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).none { it -> return "UInt:none:$it" }
    return "fell-through"
}

private fun unsignedInlineUIntReduce(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).reduce { acc, element -> return "UInt:reduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntReduceIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).reduceIndexed { index, acc, element -> return "UInt:reduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntReduceIndexedOrNull(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).reduceIndexedOrNull { index, acc, element -> return "UInt:reduceIndexedOrNull:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntReduceOrNull(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).reduceOrNull { acc, element -> return "UInt:reduceOrNull:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntRunningFold(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).runningFold("seed") { acc, element -> return "UInt:runningFold:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntRunningFoldIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).runningFoldIndexed("seed") { index, acc, element -> return "UInt:runningFoldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntRunningReduce(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).runningReduce { acc, element -> return "UInt:runningReduce:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntRunningReduceIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).runningReduceIndexed { index, acc, element -> return "UInt:runningReduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntScan(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).scan("seed") { acc, element -> return "UInt:scan:$element" }
    return "fell-through"
}

private fun unsignedInlineUIntScanIndexed(): String {
    uintArrayOf(UInt.MAX_VALUE, 2u).scanIndexed("seed") { index, acc, element -> return "UInt:scanIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongAll(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).all { it -> return "ULong:all:$it" }
    return "fell-through"
}

private fun unsignedInlineULongAny(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).any { it -> return "ULong:any:$it" }
    return "fell-through"
}

private fun unsignedInlineULongCount(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).count { it -> return "ULong:count:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFilter(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).filter { it -> return "ULong:filter:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFilterIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).filterIndexed { index, element -> return "ULong:filterIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongFilterNot(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).filterNot { it -> return "ULong:filterNot:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFind(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).find { it -> return "ULong:find:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFindLast(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).findLast { it -> return "ULong:findLast:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFirst(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).first { it -> return "ULong:first:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFirstOrNull(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).firstOrNull { it -> return "ULong:firstOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFlatMap(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).flatMap<String> { it -> return "ULong:flatMap:$it" }
    return "fell-through"
}

private fun unsignedInlineULongFold(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).fold("seed") { acc, element -> return "ULong:fold:$element" }
    return "fell-through"
}

private fun unsignedInlineULongFoldIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).foldIndexed("seed") { index, acc, element -> return "ULong:foldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongLast(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).last { it -> return "ULong:last:$it" }
    return "fell-through"
}

private fun unsignedInlineULongLastOrNull(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).lastOrNull { it -> return "ULong:lastOrNull:$it" }
    return "fell-through"
}

private fun unsignedInlineULongMapIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).mapIndexed<String> { index, element -> return "ULong:mapIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongNone(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).none { it -> return "ULong:none:$it" }
    return "fell-through"
}

private fun unsignedInlineULongReduce(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).reduce { acc, element -> return "ULong:reduce:$element" }
    return "fell-through"
}

private fun unsignedInlineULongReduceIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).reduceIndexed { index, acc, element -> return "ULong:reduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongReduceIndexedOrNull(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).reduceIndexedOrNull { index, acc, element -> return "ULong:reduceIndexedOrNull:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongReduceOrNull(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).reduceOrNull { acc, element -> return "ULong:reduceOrNull:$element" }
    return "fell-through"
}

private fun unsignedInlineULongRunningFold(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).runningFold("seed") { acc, element -> return "ULong:runningFold:$element" }
    return "fell-through"
}

private fun unsignedInlineULongRunningFoldIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).runningFoldIndexed("seed") { index, acc, element -> return "ULong:runningFoldIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongRunningReduce(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).runningReduce { acc, element -> return "ULong:runningReduce:$element" }
    return "fell-through"
}

private fun unsignedInlineULongRunningReduceIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).runningReduceIndexed { index, acc, element -> return "ULong:runningReduceIndexed:$index:$element" }
    return "fell-through"
}

private fun unsignedInlineULongScan(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).scan("seed") { acc, element -> return "ULong:scan:$element" }
    return "fell-through"
}

private fun unsignedInlineULongScanIndexed(): String {
    ulongArrayOf(ULong.MAX_VALUE, 2uL).scanIndexed("seed") { index, acc, element -> return "ULong:scanIndexed:$index:$element" }
    return "fell-through"
}

private fun caseUnsignedArrayInlineContracts() {
    println("[unsigned_array_inline_contracts]")
    println(unsignedInlineUByteAll())
    println(unsignedInlineUByteAny())
    println(unsignedInlineUByteCount())
    println(unsignedInlineUByteFilter())
    println(unsignedInlineUByteFilterIndexed())
    println(unsignedInlineUByteFilterNot())
    println(unsignedInlineUByteFind())
    println(unsignedInlineUByteFindLast())
    println(unsignedInlineUByteFirst())
    println(unsignedInlineUByteFirstOrNull())
    println(unsignedInlineUByteFlatMap())
    println(unsignedInlineUByteFold())
    println(unsignedInlineUByteFoldIndexed())
    println(unsignedInlineUByteLast())
    println(unsignedInlineUByteLastOrNull())
    println(unsignedInlineUByteMapIndexed())
    println(unsignedInlineUByteNone())
    println(unsignedInlineUByteReduce())
    println(unsignedInlineUByteReduceIndexed())
    println(unsignedInlineUByteReduceIndexedOrNull())
    println(unsignedInlineUByteReduceOrNull())
    println(unsignedInlineUByteRunningFold())
    println(unsignedInlineUByteRunningFoldIndexed())
    println(unsignedInlineUByteRunningReduce())
    println(unsignedInlineUByteRunningReduceIndexed())
    println(unsignedInlineUByteScan())
    println(unsignedInlineUByteScanIndexed())
    println(unsignedInlineUShortAll())
    println(unsignedInlineUShortAny())
    println(unsignedInlineUShortCount())
    println(unsignedInlineUShortFilter())
    println(unsignedInlineUShortFilterIndexed())
    println(unsignedInlineUShortFilterNot())
    println(unsignedInlineUShortFind())
    println(unsignedInlineUShortFindLast())
    println(unsignedInlineUShortFirst())
    println(unsignedInlineUShortFirstOrNull())
    println(unsignedInlineUShortFlatMap())
    println(unsignedInlineUShortFold())
    println(unsignedInlineUShortFoldIndexed())
    println(unsignedInlineUShortLast())
    println(unsignedInlineUShortLastOrNull())
    println(unsignedInlineUShortMapIndexed())
    println(unsignedInlineUShortNone())
    println(unsignedInlineUShortReduce())
    println(unsignedInlineUShortReduceIndexed())
    println(unsignedInlineUShortReduceIndexedOrNull())
    println(unsignedInlineUShortReduceOrNull())
    println(unsignedInlineUShortRunningFold())
    println(unsignedInlineUShortRunningFoldIndexed())
    println(unsignedInlineUShortRunningReduce())
    println(unsignedInlineUShortRunningReduceIndexed())
    println(unsignedInlineUShortScan())
    println(unsignedInlineUShortScanIndexed())
    println(unsignedInlineUIntAll())
    println(unsignedInlineUIntAny())
    println(unsignedInlineUIntCount())
    println(unsignedInlineUIntFilter())
    println(unsignedInlineUIntFilterIndexed())
    println(unsignedInlineUIntFilterNot())
    println(unsignedInlineUIntFind())
    println(unsignedInlineUIntFindLast())
    println(unsignedInlineUIntFirst())
    println(unsignedInlineUIntFirstOrNull())
    println(unsignedInlineUIntFlatMap())
    println(unsignedInlineUIntFold())
    println(unsignedInlineUIntFoldIndexed())
    println(unsignedInlineUIntLast())
    println(unsignedInlineUIntLastOrNull())
    println(unsignedInlineUIntMapIndexed())
    println(unsignedInlineUIntNone())
    println(unsignedInlineUIntReduce())
    println(unsignedInlineUIntReduceIndexed())
    println(unsignedInlineUIntReduceIndexedOrNull())
    println(unsignedInlineUIntReduceOrNull())
    println(unsignedInlineUIntRunningFold())
    println(unsignedInlineUIntRunningFoldIndexed())
    println(unsignedInlineUIntRunningReduce())
    println(unsignedInlineUIntRunningReduceIndexed())
    println(unsignedInlineUIntScan())
    println(unsignedInlineUIntScanIndexed())
    println(unsignedInlineULongAll())
    println(unsignedInlineULongAny())
    println(unsignedInlineULongCount())
    println(unsignedInlineULongFilter())
    println(unsignedInlineULongFilterIndexed())
    println(unsignedInlineULongFilterNot())
    println(unsignedInlineULongFind())
    println(unsignedInlineULongFindLast())
    println(unsignedInlineULongFirst())
    println(unsignedInlineULongFirstOrNull())
    println(unsignedInlineULongFlatMap())
    println(unsignedInlineULongFold())
    println(unsignedInlineULongFoldIndexed())
    println(unsignedInlineULongLast())
    println(unsignedInlineULongLastOrNull())
    println(unsignedInlineULongMapIndexed())
    println(unsignedInlineULongNone())
    println(unsignedInlineULongReduce())
    println(unsignedInlineULongReduceIndexed())
    println(unsignedInlineULongReduceIndexedOrNull())
    println(unsignedInlineULongReduceOrNull())
    println(unsignedInlineULongRunningFold())
    println(unsignedInlineULongRunningFoldIndexed())
    println(unsignedInlineULongRunningReduce())
    println(unsignedInlineULongRunningReduceIndexed())
    println(unsignedInlineULongScan())
    println(unsignedInlineULongScanIndexed())
}

private fun caseUnsignedArrayOnEach() {
    val bytes = ubyteArrayOf(255.toUByte())
    val shorts = ushortArrayOf(65535.toUShort())
    val ints = uintArrayOf(UInt.MAX_VALUE)
    val longs = ulongArrayOf(1uL shl 63, ULong.MAX_VALUE)
    val a: UByteArray = bytes.onEach(action = { print("b:$it,") })
    val b: UShortArray = shorts.onEach { print("s:$it,") }
    val c: UIntArray = ints.onEach { print("i:$it,") }
    var seen = 0
    val d: ULongArray = longs.onEach {
        print("l:$it,")
        if (seen++ == 0) longs[1] = 42uL
    }
    println()
    a[0] = 1.toUByte()
    b[0] = 2.toUShort()
    c[0] = 3u
    d[0] = ULong.MAX_VALUE
    println("${bytes[0]},${shorts[0]},${ints[0]},${longs[0]}")
    println(unsignedOnEachReturn(longs))
    println(ubyteArrayOf().onEach { print("unexpected") }.size)
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseEdgeUnsignedPrimitiveArrayCopyOfNewSizeAndInit() {
    val ubytes = ubyteArrayOf()
    val ubyteGrow = ubytes.copyOf(2)
    println(ubyteGrow.size)

    val ushorts = ushortArrayOf()
    val ushortGrow = ushorts.copyOf(1)
    println(ushortGrow.size)

    val uints = uintArrayOf(10u, 20u)
    val uintGrow = uints.copyOf(4) { 700u }
    println(uintGrow.size)
    println(uintGrow[0])
    println(uintGrow[1])
    println(uintGrow[2])
    println(uintGrow[3])
    uintGrow[0] = 99u
    println(uints[0])

    val uintShrink = uints.copyOf(1)
    println(uintShrink.size)
    println(uintShrink[0])

    val ulongs = ulongArrayOf(100uL)
    val ulongGrow = ulongs.copyOf(3) { 9000uL }
    println(ulongGrow[0])
    println(ulongGrow[1])
    println(ulongGrow[2])
}

private fun caseEdgeUnsignedPrimitiveArrayCopyOfRangeReturnsUnsignedArrays() {
    val ubytes = ubyteArrayOf()
    val ubyteCopy = ubytes.copyOfRange(0, 0)
    println(ubyteCopy.size)

    val ushorts = ushortArrayOf()
    val ushortCopy = ushorts.copyOfRange(0, 0)
    println(ushortCopy.size)

    val uints = uintArrayOf(100u, 200u, 300u)
    val uintCopy = uints.copyOfRange(1, 3)
    println(uintCopy.size)
    println(uintCopy[0])
    uintCopy[0] = 900u
    println(uints[1])
    println(uintCopy[0])

    val ulongs = ulongArrayOf(1000uL, 2000uL, 3000uL)
    val ulongCopy = ulongs.copyOfRange(0, 2)
    println(ulongCopy.size)
    println(ulongCopy[1])
    ulongCopy[1] = 9000uL
    println(ulongs[1])
    println(ulongCopy[1])
}

private class UnsignedFlatMapDest(
    private val inner: MutableList<String?> = mutableListOf()
) : MutableCollection<String?> by inner {
    val events = StringBuilder()
    override fun add(element: String?): Boolean {
        events.append("add:").append(element).append(";")
        return inner.add(element)
    }
    override fun addAll(elements: Collection<String?>): Boolean {
        events.append("all:").append(elements).append(";")
        return inner.addAll(elements)
    }
    fun values(): String = inner.toString()
}
private class UnsignedFlatMapIterable(private val data: List<String?>) : Iterable<String?> {
    override fun iterator(): Iterator<String?> = data.iterator()
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedFlatMapReturn(a: UIntArray, destination: MutableList<String>): String {
    a.flatMapIndexedTo(destination) { index, value ->
        if (index == 1) return "exit:$value"
        listOf(value.toString())
    }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayFlatMapDestinations() {
    println(ubyteArrayOf(255u, 1u).flatMapIndexed { i, v -> listOf("$i:$v") })
    println(ushortArrayOf(65535u, 2u).flatMapIndexed { i, v -> listOf("$i:$v") })
    println(uintArrayOf(UInt.MAX_VALUE, 3u).flatMapIndexed { i, v -> listOf("$i:$v") })
    println(ulongArrayOf(ULong.MAX_VALUE, 4uL).flatMapIndexed { i, v -> listOf("$i:$v") })
    val a = UnsignedFlatMapDest()
    val b = UnsignedFlatMapDest()
    println(ubyteArrayOf(255u, 1u).flatMapTo(a) { listOf(it.toString(), null) } === a)
    println(ushortArrayOf(65535u).flatMapTo(a) { UnsignedFlatMapIterable(listOf(it.toString())) } === a)
    println(uintArrayOf(UInt.MAX_VALUE).flatMapTo(a) { listOf(it.toString()) } === a)
    println(ulongArrayOf(ULong.MAX_VALUE).flatMapTo(a) { listOf(it.toString()) } === a)
    println(ubyteArrayOf(255u, 1u).flatMapIndexedTo(b) { i, v -> listOf("$i:$v", null) } === b)
    println(ushortArrayOf(65535u).flatMapIndexedTo(b) { i, v -> UnsignedFlatMapIterable(listOf("$i:$v")) } === b)
    println(uintArrayOf(UInt.MAX_VALUE).flatMapIndexedTo(b) { i, v -> listOf("$i:$v") } === b)
    println(ulongArrayOf(ULong.MAX_VALUE).flatMapIndexedTo(b) { i, v -> listOf("$i:$v") } === b)
    println(a.values())
    println(a.events)
    println(b.values())
    println(b.events)
    val output = mutableListOf("seed")
    println(unsignedFlatMapReturn(uintArrayOf(2u, 3u, 4u), output))
    println(output)
    var visited = 0
    println(uintArrayOf().flatMapTo(output) { visited++; listOf(it.toString()) } === output)
    println(visited)
    try { uintArrayOf(1u, 2u).flatMapTo(output) { if (it == 2u) throw IllegalArgumentException("callback"); listOf(it.toString()) } } catch(e: IllegalArgumentException) { println(e.message) }
    println(output)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArrayElementAtOrNull() {
    val bytes = ubyteArrayOf(0.toUByte(), 255.toUByte())
    val shorts = ushortArrayOf(0.toUShort(), 65535.toUShort())
    val ints = uintArrayOf(0u, UInt.MAX_VALUE)
    val longs = ulongArrayOf(0uL, 1uL shl 63, ULong.MAX_VALUE)
    println(bytes.elementAtOrNull(index = 1))
    println(shorts.elementAtOrNull(index = 1))
    println(ints.elementAtOrNull(index = 1))
    println(longs.elementAtOrNull(index = 1))
    println(longs.elementAtOrNull(index = 2))
    println(bytes.elementAtOrNull(-1))
    println(shorts.elementAtOrNull(shorts.size))
    println(ints.elementAtOrNull(Int.MIN_VALUE))
    println(longs.elementAtOrNull(Int.MAX_VALUE))
    println(ulongArrayOf().elementAtOrNull(0))
}

private fun caseEdgeListToIntArrayRoundTrip() {
    val list = listOf(5, 10, 15)
    val arr = list.toIntArray()
    println(arr.size)
    println(arr[0])
    println(arr[2])

    // Modify array; list should be unaffected
    arr[0] = 99
    println(list[0])
    println(arr[0])
}

private fun caseEdgeListToByteArrayRoundTrip() {
    val list = listOf(1.toByte(), (-2).toByte(), 127.toByte())
    val arr = list.toByteArray()
    println(arr.size)
    println(arr[0])
    println(arr[1])
    println(arr[2])

    arr[0] = (-8).toByte()
    println(list[0])
    println(arr[0])
}

private fun caseEdgeListToLongArrayRoundTrip() {
    val list = listOf(5L, 10L, 15L)
    val arr = list.toLongArray()
    println(arr.size)
    println(arr[0])
    println(arr[2])

    arr[0] = 99L
    println(list[0])
    println(arr[0])
}

private fun caseEdgeListToBooleanArrayRoundTrip() {
    val list = listOf(true, false, true)
    val arr = list.toBooleanArray()
    println(arr.size)
    println(if (arr[0]) "T" else "F")
    println(if (arr[1]) "T" else "F")

    arr[1] = true
    println(if (list[1]) "T" else "F")
    println(if (arr[1]) "T" else "F")
}

private fun caseEdgeListToShortArrayRoundTrip() {
    val list = listOf(1.toShort(), (-2).toShort(), 32767.toShort())
    val arr = list.toShortArray()
    println(arr.size)
    println(arr[0])
    println(arr[1])
    println(arr[2])

    arr[0] = 7.toShort()
    println(list[0])
    println(arr[0])
}

private fun caseEdgeListToDoubleArrayRoundTrip() {
    val list = listOf(1.5, -2.25, 0.5)
    val arr = list.toDoubleArray()
    println(arr.size)
    println(arr[0])
    println(arr[1])
    println(arr[2])

    arr[0] = 9.25
    println(list[0])
    println(arr[0])
}

private fun caseEdgeListToFloatArrayRoundTrip() {
    val list = listOf(1.5f, -2.25f, 0.5f)
    val arr = list.toFloatArray()
    println(arr.size)
    println(arr[0])
    println(arr[1])
    println(arr[2])

    arr[0] = 9.25f
    println(list[0])
    println(arr[0])
}

private fun caseArrayReadOnlyEndpointsAcceptWidening() {
    val concrete = arrayOf(11, 22)
    val projected: Array<out Int> = concrete
    val nullable: Array<out Int?> = arrayOf(null, 42)
    val empty = arrayOf<Int>()

    println(concrete.first<Number>())
    println(projected.last<Number>())
    println(nullable.firstOrNull<Number?>())
    println(nullable.lastOrNull<Number?>())
    println(empty.lastOrNull<Number>())
    println(concrete.any<Number>())
    println(projected.none<Number>())
    println(concrete.count<Number>())
}

private fun caseEdgeBoxedIntArrayContentHashCode() {
    val a = arrayOf(1, 2, 3)
    val b = arrayOf(1, 2, 3)
    val c = arrayOf(1, 2, 4)
    // Same content → same hash
    println(a.contentHashCode() == b.contentHashCode())
    // Different content → different hash (standard Kotlin polynomial hash)
    println(a.contentHashCode() == c.contentHashCode())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseEdgeArrayContentAndJoinToStringOverloads() {
    val boxed = arrayOf<Any>(1, "two", 3)
    println(boxed.contentToString())
    println(intArrayOf(1, -2, 3).contentToString())
    println(byteArrayOf(1, (-1).toByte()).contentToString())
    println(shortArrayOf(2, (-3).toShort()).contentToString())
    println(longArrayOf(1L, 4000000000L).contentToString())
    println(floatArrayOf(1.5f, -2.0f).contentToString())
    println(doubleArrayOf(2.25, -0.5).contentToString())
    println(booleanArrayOf(true, false).contentToString())
    println(charArrayOf('a', 'Z').contentToString())
    println(ubyteArrayOf(1.toUByte(), 255.toUByte()).contentToString())
    println(ushortArrayOf(1.toUShort(), 65535.toUShort()).contentToString())
    println(uintArrayOf(1u, 4000000000u).contentToString())
    println(ulongArrayOf(1uL, 4000000000uL).contentToString())
    println(boxed.joinToString(","))
    println(intArrayOf(1, -2, 3).joinToString(","))
    println(byteArrayOf(1, (-1).toByte()).joinToString(","))
    println(shortArrayOf(2, (-3).toShort()).joinToString(","))
    println(longArrayOf(1L, 4000000000L).joinToString(","))
    println(floatArrayOf(1.5f, -2.0f).joinToString(","))
    println(doubleArrayOf(2.25, -0.5).joinToString(","))
    println(booleanArrayOf(true, false).joinToString(","))
    println(charArrayOf('a', 'Z').joinToString(","))
    println(ubyteArrayOf(1.toUByte(), 255.toUByte()).joinToString(","))
    println(ushortArrayOf(1.toUShort(), 65535.toUShort()).joinToString(","))
    println(uintArrayOf(1u, 4000000000u).joinToString(","))
    println(ulongArrayOf(1uL, 4000000000uL).joinToString(","))
    println(doubleArrayOf(1.5, 2.5).joinToString())
    println(booleanArrayOf(true, false, true).joinToString(prefix = "[", postfix = "]"))
    println(charArrayOf('a', 'b', 'c').joinToString(""))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseEdgeSourceBackedArrayContentNullFloatingUnsignedEdges() {
    val genericA: Array<Int?> = arrayOf(1, null, 3)
    val genericB: Array<Int?> = arrayOf(1, null, 3)
    val genericC: Array<Int?> = arrayOf(1, 2, 3)
    println(genericA.contentEquals(genericB))
    println(genericA.contentEquals(genericC))
    println(genericA.contentEquals(null))
    val nullableGeneric: Array<Int>? = null
    println(nullableGeneric.contentEquals(null))
    println(genericA.contentHashCode() == genericB.contentHashCode())

    val nested: Array<Any?> = arrayOf(
        arrayOf(arrayOf(1, 2)),
        intArrayOf(3, 4),
        arrayOfNulls<String>(1)
    )
    val nestedSame: Array<Any?> = arrayOf(
        arrayOf(arrayOf(1, 2)),
        intArrayOf(3, 4),
        arrayOfNulls<String>(1)
    )
    println(nested.contentDeepEquals(nestedSame))
    println(nested.contentDeepHashCode() == nestedSame.contentDeepHashCode())
    println(nested.contentDeepToString())

    val mixed = arrayOf<Any?>(arrayOf(1, 2), arrayOf("x", "y"), intArrayOf(3, 4))
    println(mixed.contentDeepToString())

    val left = arrayOf(arrayOf(1, 2), arrayOf("x"))
    val same = arrayOf(arrayOf(1, 2), arrayOf("x"))
    val differentNested = arrayOf(arrayOf(1, 3), arrayOf("x"))
    val shallowSameShape = arrayOf(arrayOf(1, 2), arrayOf("x"))

    println(left.contentDeepHashCode() == same.contentDeepHashCode())
    println(left.contentDeepHashCode() == differentNested.contentDeepHashCode())
    println(left.contentHashCode() == shallowSameShape.contentHashCode())
    println(left.contentDeepEquals(same))
    println(left.contentDeepEquals(differentNested))
    println(left.contentEquals(shallowSameShape))

    val primitiveLeft = arrayOf<Any?>(intArrayOf(1, 2), booleanArrayOf(true, false))
    val primitiveSame = arrayOf<Any?>(intArrayOf(1, 2), booleanArrayOf(true, false))
    val primitiveDifferent = arrayOf<Any?>(intArrayOf(1, 2), booleanArrayOf(false, true))

    println(primitiveLeft.contentDeepHashCode() == primitiveSame.contentDeepHashCode())
    println(primitiveLeft.contentDeepHashCode() == primitiveDifferent.contentDeepHashCode())
    println(primitiveLeft.contentDeepEquals(primitiveSame))
    println(primitiveLeft.contentDeepEquals(primitiveDifferent))

    val self: Array<Any?> = arrayOfNulls(1)
    self[0] = self
    println(self.contentDeepEquals(self))
    println(self.contentDeepToString())

    val floats = floatArrayOf(Float.NaN, -0.0f)
    val sameFloats = floatArrayOf(Float.NaN, -0.0f)
    val differentZero = floatArrayOf(Float.NaN, 0.0f)
    println(floats.contentEquals(sameFloats))
    println(floats.contentEquals(differentZero))
    println(floats.contentHashCode() == sameFloats.contentHashCode())
    println(floats.contentToString())

    val unsigned = uintArrayOf(1u, 4_000_000_000u)
    val sameUnsigned = uintArrayOf(1u, 4_000_000_000u)
    println(unsigned.contentEquals(sameUnsigned))
    println(unsigned.contentHashCode() == sameUnsigned.contentHashCode())
    println(unsigned.contentToString())
    println(unsigned.contentEquals(null))
}

private fun caseEdgeByteArrayElementNotEqualsInsideUntilRangeLoop() {
    val a = byteArrayOf(1, 2, 3, 4)
    val b = byteArrayOf(1, 2, 3, 4)
    var match = true
    for (i in 0 until a.size) {
        if (a[i] != b[i]) {
            match = false
        }
    }
    println(match)

    val c = byteArrayOf(1, 2, 3, 5)
    var match2 = true
    for (i in 0 until a.size) {
        if (a[i] != c[i]) {
            match2 = false
        }
    }
    println(match2)
}

private fun caseEdgeRangeRandomEdgeCases() {
    val intValue = (1..5).random()
    println(
        intValue == 1 ||
        intValue == 2 ||
        intValue == 3 ||
        intValue == 4 ||
        intValue == 5
    )

    val longValue = (1L..5L).random()
    println(
        longValue == 1L ||
        longValue == 2L ||
        longValue == 3L ||
        longValue == 4L ||
        longValue == 5L
    )

    val charValue = ('a'..'f').random()
    println(
        charValue == 'a' ||
        charValue == 'b' ||
        charValue == 'c' ||
        charValue == 'd' ||
        charValue == 'e' ||
        charValue == 'f'
    )

    val uintValue = (1u..5u).random()
    println(
        uintValue == 1u ||
        uintValue == 2u ||
        uintValue == 3u ||
        uintValue == 4u ||
        uintValue == 5u
    )

    val ulongValue = (1uL..5uL).random()
    println(
        ulongValue == 1uL ||
        ulongValue == 2uL ||
        ulongValue == 3uL ||
        ulongValue == 4uL ||
        ulongValue == 5uL
    )

    val random = Random(7)

    val randomCharValue = ('a'..'z').random(random)
    val randomIntValue = (10..20).random(random)
    val randomLongValue = (100L..110L).random(random)
    val randomUIntValue = (10u..20u).random(random)
    val randomULongValue = (100uL..110uL).random(random)

    println(randomCharValue in 'a'..'z')
    println(randomIntValue in 10..20)
    println(randomLongValue in 100L..110L)
    println(randomUIntValue in 10u..20u)
    println(randomULongValue in 100uL..110uL)
}

private class RecordingRandom : Random() {
    override fun nextBits(bitCount: Int): Int = error("unexpected nextBits")
    override fun nextInt(): Int = 17
    override fun nextLong(): Long = 33L
    override fun nextInt(from: Int, until: Int): Int = from
    override fun nextLong(from: Long, until: Long): Long = from
}

private class UnsignedRangeCountingRandom: Random() {
    var calls=0
    override fun nextBits(bitCount: Int): Int { calls++; return 0 }
}
private class UnsignedRangeFailingRandom(val invalid: Boolean): Random() {
    override fun nextBits(bitCount: Int): Int {
        if(invalid) throw IllegalArgumentException("invalid random")
        throw IllegalStateException("random")
    }
}
private fun caseUnsignedRandomRangeSourceContracts() {
    for (seed in listOf(0,42,-17)) {
        for (range in listOf(1u..100u, 0u..255u, 0x7fffffffu..0x80000001u, UInt.MIN_VALUE..UInt.MAX_VALUE, (UInt.MAX_VALUE-3u)..UInt.MAX_VALUE, UInt.MIN_VALUE..(UInt.MIN_VALUE+3u), UInt.MAX_VALUE..UInt.MAX_VALUE)) {
            val a=Random(seed); println(a.nextUInt(range)); println(a.nextInt())
            val b=Random(seed); println(range.randomOrNull(b)); println(b.nextInt())
            val c=Random(seed); println(range.random(c)); println(c.nextInt())
        }
        for (range in listOf(1uL..100uL, 0uL..255uL, 0x7fffffffffffffffuL..0x8000000000000001uL, ULong.MIN_VALUE..ULong.MAX_VALUE, (ULong.MAX_VALUE-3uL)..ULong.MAX_VALUE, ULong.MIN_VALUE..(ULong.MIN_VALUE+3uL), ULong.MAX_VALUE..ULong.MAX_VALUE)) {
            val a=Random(seed); println(a.nextULong(range)); println(a.nextInt())
            val b=Random(seed); println(range.randomOrNull(b)); println(b.nextInt())
            val c=Random(seed); println(range.random(c)); println(c.nextInt())
        }
        val r=Random(seed)
        println((1u..0u).randomOrNull(r))
        println((1uL..0uL).randomOrNull(r))
        println(r.nextInt())
    }
    val r=UnsignedRangeCountingRandom()
    println((1u..100u).randomOrNull(r));println((1uL..100uL).randomOrNull(r));println(r.calls)
    for (invalid in listOf(false,true)) {
        for (block in listOf<() -> Any?>({ (1u..100u).randomOrNull(UnsignedRangeFailingRandom(invalid)) }, { (1uL..100uL).randomOrNull(UnsignedRangeFailingRandom(invalid)) }, { (1u..100u).random(UnsignedRangeFailingRandom(invalid)) }, { (1uL..100uL).random(UnsignedRangeFailingRandom(invalid)) })) {
            try { block(); println("accepted") } catch(e: IllegalStateException) { println("state:" + e.message) } catch(e: IllegalArgumentException) { println("arg:" + e.message) } catch(e: NoSuchElementException) { println("empty:" + e.message) }
        }
    }
    try { Random(42).nextUInt(5u..3u) } catch(e: IllegalArgumentException){println(e.message)}
    try { Random(42).nextULong(5uL..3uL) } catch(e: IllegalArgumentException){println(e.message)}
    try { (5u..3u).random(Random(42)) } catch(e: NoSuchElementException){println(e.message)}
    try { (5uL..3uL).random(Random(42)) } catch(e: NoSuchElementException){println(e.message)}
}

private fun caseSeededRangeRandomAndRandomOrNull() {
    println((1..100).random(Random(42)))
    println((1..100).randomOrNull(Random(42)))
    println((1L..100L).random(Random(42)))
    println((1L..100L).randomOrNull(Random(42)))
    println(('a'..'z').random(Random(42)))
    println(('a'..'z').randomOrNull(Random(42)))
    println((1u..100u).random(Random(42)))
    println((1u..100u).randomOrNull(Random(42)))
    println((1uL..100uL).random(Random(42)))
    println((1uL..100uL).randomOrNull(Random(42)))
}

private fun caseSeededAndEmptyRanges() {
    println("[seeded_and_empty_ranges]")
    val a = Random(42)
    val b = Random(42)
    println(a.nextInt(-7..20) == b.nextInt(-7, 21))
    println(a.nextInt(Int.MAX_VALUE - 50..Int.MAX_VALUE) == b.nextInt(Int.MAX_VALUE - 51, Int.MAX_VALUE) + 1)
    println(a.nextInt(Int.MIN_VALUE..Int.MAX_VALUE) == b.nextInt())
    println(a.nextLong(-7L..20L) == b.nextLong(-7L, 21L))
    println(a.nextLong(Long.MAX_VALUE - 50L..Long.MAX_VALUE) == b.nextLong(Long.MAX_VALUE - 51L, Long.MAX_VALUE) + 1L)
    println(a.nextLong(Long.MIN_VALUE..Long.MAX_VALUE) == b.nextLong())
    try {
        a.nextInt(5..4)
        println("No exception")
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
    }
    try {
        a.nextLong(8L..3L)
        println("No exception")
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
    }
    println(a.nextInt() == b.nextInt())
}

private fun unsignedArrayZipNonlocal(): String {
    ulongArrayOf(ULong.MAX_VALUE, 1uL).zip(ulongArrayOf(1uL, 0uL)) { a, b ->
        if (a == ULong.MAX_VALUE && b == 1uL) return "nonlocal"
        a
    }
    return "missing nonlocal"
}
private fun caseUnsignedZipArrays() {
    val bytes = ubyteArrayOf(255u, 1u)
    val shorts = ushortArrayOf(65535u, 1u)
    val ints = uintArrayOf(UInt.MAX_VALUE, 1u)
    val longs = ulongArrayOf(ULong.MAX_VALUE, 1uL)
    println(bytes zip ubyteArrayOf(1u))
    println(shorts zip ushortArrayOf(2u))
    println(ints zip uintArrayOf(3u))
    println(longs zip ulongArrayOf(4uL))
    val names: Array<out String?> = arrayOf(null, "two", "ignored")
    println(bytes zip names)
    println(shorts zip names)
    println(ints zip names)
    println(longs zip names)
    println(bytes.zip(other = ubyteArrayOf(9u)) { a, b -> "$a/$b" })
    println(shorts.zip(ushortArrayOf(8u)) { a, b -> "$a/$b" })
    println(ints.zip(uintArrayOf(7u)) { a, b -> "$a/$b" })
    println(longs.zip(ulongArrayOf(6uL)) { a, b -> "$a/$b" })
    println(bytes.zip(other = names, transform = { a, b -> if (b == null) null else "$a/$b" }))
    println(shorts.zip(names) { a, b -> "$a/$b" })
    println(ints.zip(names) { a, b -> "$a/$b" })
    println(longs.zip(names) { a, b -> "$a/$b" })
    val snapshot = longs zip names
    longs[0] = 0uL
    println(snapshot)
    println(longs.zip(names) { a, b ->
        if (a == 0uL) longs[1] = ULong.MAX_VALUE
        "$a/$b"
    })
    println(ulongArrayOf() zip names)
    println(longs zip ulongArrayOf())
    println(unsignedArrayZipNonlocal())
    try {
        longs.zip(names) { a, b -> if (b == "two") throw IllegalArgumentException("zip") else a }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun caseVirtualDispatch() {
    println("[virtual_dispatch]")
    val custom: Random = RecordingRandom()
    println(custom.nextInt(8..10) == 8)
    println(custom.nextLong((Long.MAX_VALUE - 3L)..Long.MAX_VALUE) == Long.MAX_VALUE - 3L)
    println(custom.nextInt(Int.MIN_VALUE..Int.MAX_VALUE) == 17)
    println(custom.nextLong(Long.MIN_VALUE..Long.MAX_VALUE) == 33L)
}

private class UnsignedExtremaProbe : Comparator<Any> {
    val events = StringBuilder()
    override fun compare(a: Any, b: Any): Int {
        events.append(a.toString()).append(":").append(b.toString()).append(",")
        return 0
    }
}
private class UnsignedExtremaThrow : Comparator<ULong> {
    override fun compare(a: ULong, b: ULong): Int = throw IllegalArgumentException("compare")
}
private class UnsignedArrayMinSelectorKey(val score: Int, val label: String, private val comparisons: StringBuilder): Comparable<UnsignedArrayMinSelectorKey> {
    override fun compareTo(other: UnsignedArrayMinSelectorKey): Int {
        comparisons.append(label).append(":").append(other.label).append(";")
        return score.compareTo(other.score)
    }
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayMinSelectorNonlocal(values: UIntArray): String {
    values.minOf { if (it > 5u) return "exit:$it"; it }
    return "finished"
}
@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedArraySelectorMinOf() {
    println(ubyteArrayOf(255u, 128u, 17u).minOf { it })
    println(ushortArrayOf(65535u, 32768u, 1u).minOf { it })
    println(uintArrayOf(UInt.MAX_VALUE, 2147483648u, 23u).minOf(selector = { it }))
    println(ulongArrayOf(ULong.MAX_VALUE, 9223372036854775808uL, 1uL).minOf { it })
    var order = ""
    val comparisons = StringBuilder()
    val tie = uintArrayOf(2u, 3u, 4u).minOf { order += ":$it"; UnsignedArrayMinSelectorKey(2, it.toString(), comparisons) }
    println("${tie.label}$order|$comparisons")
    val d: Double = ulongArrayOf(0uL, 1uL).minOf { if (it == 0uL) Double.NaN else 2.0 }
    println(d.isNaN())
    val f: Float = ushortArrayOf(2u, 1u).minOf { if (it == 1.toUShort()) Float.NaN else 2.0f }
    println(f.isNaN())
    val zeroD: Double = uintArrayOf(0u, 1u).minOf { if (it == 0u) -0.0 else 0.0 }
    val zeroF: Float = ubyteArrayOf(1u, 0u).minOf { if (it == 0.toUByte()) -0.0f else 0.0f }
    println(1.0 / zeroD)
    println(1.0f / zeroF)
    var visited = 0
    println(ulongArrayOf(42uL).minOf { visited++; it.toString() })
    println(visited)
    try { uintArrayOf().minOf { visited++; it } } catch (e: NoSuchElementException) { println("empty:$visited") }
    try { uintArrayOf(1u, 2u, 3u).minOf { if (it == 2u) throw IllegalArgumentException("callback"); it } } catch (e: IllegalArgumentException) { println(e.message) }
    println(unsignedArrayMinSelectorNonlocal(uintArrayOf(0u, 6u, 7u)))
}

private fun caseUnsignedArrayComparatorExtrema() {
    val tie = UnsignedExtremaProbe()
    println(ubyteArrayOf(255u, 1u).maxWith(tie))
    println(ushortArrayOf(65535u, 1u).minWith(tie))
    println(uintArrayOf(UInt.MAX_VALUE, 1u).maxWithOrNull(tie))
    println(ulongArrayOf(ULong.MAX_VALUE, 1u, 9223372036854775808uL).minWithOrNull(tie))
    println(ubyteArrayOf(255u, 1u).minWithOrNull(tie))
    println(ushortArrayOf(65535u, 1u).maxWithOrNull(tie))
    println(uintArrayOf(UInt.MAX_VALUE, 1u).minWith(tie))
    println(ulongArrayOf(ULong.MAX_VALUE, 1u).maxWith(tie))
    println(ulongArrayOf().maxWithOrNull(tie))
    println(ulongArrayOf(ULong.MAX_VALUE).minWith(tie))
    println(tie.events.toString())
    val order = Comparator<ULong> { a, b -> a.compareTo(b) }
    val values = ulongArrayOf(2uL, ULong.MAX_VALUE, 1uL)
    println(values.maxWith(order))
    println(values.minWith(order))
    try {
        ulongArrayOf().maxWith(order)
        println("missing maxWith exception")
    } catch (e: NoSuchElementException) {
        println("empty maxWith: ${e.message}")
    }
    try {
        ulongArrayOf().minWith(order)
        println("missing minWith exception")
    } catch (e: NoSuchElementException) {
        println("empty minWith: ${e.message}")
    }
    try {
        values.maxWith(UnsignedExtremaThrow())
        println("missing compare exception")
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun intRangeFoldNonLocalReturn(r: IntRange): String {
    r.fold("seed") { acc, element ->
        if (element == 2) return "range:$acc:$element"
        "$acc:$element"
    }
    return "miss"
}

private fun intProgressionFoldIndexedNonLocalReturn(r: IntProgression): String {
    r.foldIndexed("seed") { index, acc, element ->
        if (index == 1) return "progression:$index:$acc:$element"
        "$acc:$element"
    }
    return "miss"
}

private fun caseIntRangeOrdinaryInlineFold() {
    println(intRangeFoldNonLocalReturn(1..3))
    println(intProgressionFoldIndexedNonLocalReturn(5 downTo 1 step 2))
    println(intRangeFoldNonLocalReturn(3..1))
    println(intProgressionFoldIndexedNonLocalReturn(1 downTo 3))
    println((1..3).fold<Int, String>("seed") { acc, element -> "$acc:$element" })
    println((1..3).foldIndexed(operation = { index, acc, element -> "$acc:$index:$element" }, initial = "seed"))
}

private fun caseDefaultRangeMaxima() {
    println("[default_range_maxima]")
    val c: Random = Random.Default
    println(c.nextInt(Int.MAX_VALUE..Int.MAX_VALUE) == Int.MAX_VALUE)
    println(c.nextLong(Long.MAX_VALUE..Long.MAX_VALUE) == Long.MAX_VALUE)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightIndexedOrNull() {
    val visits = mutableListOf<String>()
    val source = uintArrayOf(UInt.MAX_VALUE, 10u, 2u)
    val reduced: UInt? = source.reduceRightIndexedOrNull(operation = { index, value, acc ->
        visits.add("$index:$value:$acc")
        if (index == 1) source[0] = UInt.MAX_VALUE - 1u
        value - acc + index.toUInt()
    })
    val byte: UByte? = ubyteArrayOf(255u).reduceRightIndexedOrNull { _, _, _ -> 0u }
    val short: UShort? = ushortArrayOf().reduceRightIndexedOrNull { _, _, _ -> 65535u }
    val long: ULong? = ulongArrayOf(ULong.MAX_VALUE, 1uL).reduceRightIndexedOrNull { _, value, _ -> value }
    println(visits.joinToString())
    println(reduced?.toString())
    println(byte?.toString())
    println(short == null)
    println(long?.toString())
    println(unsignedArrayReduceRightIndexedOrNullNonLocal())
    try {
        uintArrayOf(5u, 3u).reduceRightIndexedOrNull { _, _, _ -> throw IllegalArgumentException("callback") }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightIndexedOrNullNonLocal(): String {
    uintArrayOf(2u, 1u).reduceRightIndexedOrNull { _, _, _ -> return "non-local" }
    return "missed"
}

private fun caseEdgeRandomNextLongRange() {
    val r = Random(7)
    val value = r.nextLong(10L..15L)
    println(value >= 10L && value <= 15L)

    try {
        r.nextLong(15L..10L)
        println(false)
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(true)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightOrNull() {
    val visits = mutableListOf<UInt>()
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 1u)
    val reduced: UInt? = source.reduceRightOrNull(operation = { value, acc ->
        visits.add(value)
        if (value == 2u) source[0] = UInt.MAX_VALUE - 1u
        value - acc
    })
    val byte: UByte? = ubyteArrayOf(255u).reduceRightOrNull { _, _ -> 0u }
    val short: UShort? = ushortArrayOf().reduceRightOrNull { _, _ -> 65535u }
    val long: ULong? = ulongArrayOf(ULong.MAX_VALUE, 1uL).reduceRightOrNull { value, _ -> value }
    println(visits.joinToString())
    println(reduced?.toString())
    println(byte?.toString())
    println(short == null)
    println(long?.toString())
    println(unsignedArrayReduceRightOrNullNonLocal())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayReduceRightOrNullNonLocal(): String {
    uintArrayOf(2u, 1u).reduceRightOrNull { _, _ -> return "non-local" }
    return "missed"
}

private class UnsignedPlusTrace(val log: StringBuilder, val fail: String) : Collection<ULong> {
    private fun event(value: String) {
        log.append(value).append(";")
        if (fail == value) throw IllegalStateException(value)
    }
    override val size: Int
        get() { event("size"); return 2 }
    override fun isEmpty(): Boolean = false
    override fun contains(element: ULong): Boolean = true
    override fun containsAll(elements: Collection<ULong>): Boolean = true
    override fun iterator(): Iterator<ULong> {
        event("iterator")
        return object : Iterator<ULong> {
            private var index = 0
            override fun hasNext(): Boolean {
                event("has:$index")
                return index < 2
            }
            override fun next(): ULong {
                event("next:$index")
                return if (index++ == 0) ULong.MAX_VALUE else 9223372036854775808uL
            }
        }
    }
}

private fun caseUnsignedPlusCollection() {
    println((ubyteArrayOf(1u) + listOf<UByte>(255u)).joinToString())
    println((ushortArrayOf(2u) + listOf<UShort>(65535u)).joinToString())
    println((uintArrayOf(3u) + listOf<UInt>(UInt.MAX_VALUE)).joinToString())
    val source = ulongArrayOf(4uL, 4uL)
    val empty = source.plus(elements = emptyList())
    source[0] = 0uL
    println(empty.joinToString())
    println((ulongArrayOf() + listOf(ULong.MAX_VALUE)).joinToString())
    for (failure in arrayOf("", "size", "iterator", "has:0", "next:1")) {
        val log = StringBuilder()
        val result = try {
            (source + UnsignedPlusTrace(log, failure)).joinToString()
        } catch (e: IllegalStateException) {
            "caught:" + e.message
        }
        println("$result | $log")
    }
}

private fun caseEdgeRandomNextIntRange() {
    val r = Random(7)
    val value = r.nextInt(10..15)
    println(value >= 10 && value <= 15)
    val range = 20..25
    val variableRangeValue = r.nextInt(range)
    println(variableRangeValue >= 20 && variableRangeValue <= 25)

    try {
        r.nextInt(15..10)
        println(false)
    } catch (_: IllegalArgumentException) {
        println("IllegalArgumentException")
        println(true)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropWhile() {
    val visits = mutableListOf<UInt>()
    val source = uintArrayOf(2u, UInt.MAX_VALUE, 9u, 0u)
    val suffix: List<UInt> = source.dropWhile(predicate = {
        visits.add(it)
        if (it == UInt.MAX_VALUE) {
            source[1] = 7u
            source[2] = 8u
        }
        it < 3u
    })
    val bytes: List<UByte> = ubyteArrayOf(255u).dropWhile { false }
    val shorts: List<UShort> = ushortArrayOf(65535u).dropWhile { true }
    val longs: List<ULong> = ulongArrayOf(0uL, ULong.MAX_VALUE, 2uL).dropWhile { it == 0uL }
    println(visits.joinToString())
    println(suffix.joinToString())
    println(bytes.joinToString())
    println(shorts.size)
    println(longs.joinToString())
    println(uintArrayOf().dropWhile { false }.size)
    println(unsignedArrayDropWhileNonLocal())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropWhileNonLocal(): String {
    uintArrayOf(1u).dropWhile { return "non-local" }
    return "missed"
}

private class SignedRangeCountingRandom: Random() {
    var calls=0
    override fun nextBits(bitCount: Int): Int { calls++; return 0 }
}
private class SignedRangeFailingRandom(val invalid: Boolean): Random() {
    override fun nextBits(bitCount: Int): Int {
        if(invalid) throw IllegalArgumentException("invalid random")
        throw IllegalStateException("random")
    }
}
private fun caseSignedRangeRandomOrNullCallbacksAndBounds() {
    for (seed in listOf(0, 42, -17)) {
        for (range in listOf(1..100, -50..50, 0..255, -1..0, Int.MIN_VALUE..Int.MAX_VALUE, (Int.MAX_VALUE-3)..Int.MAX_VALUE, Int.MIN_VALUE..(Int.MIN_VALUE+3), Int.MIN_VALUE..Int.MIN_VALUE, 1..0)) {
            val r = Random(seed); println(range.randomOrNull(r)); println(r.nextInt())
        }
        for (range in listOf(1L..100L, -50L..50L, 0L..255L, -1L..0L, Long.MIN_VALUE..Long.MAX_VALUE, (Long.MAX_VALUE-3L)..Long.MAX_VALUE, Long.MIN_VALUE..(Long.MIN_VALUE+3L), Long.MIN_VALUE..Long.MIN_VALUE, 1L..0L)) {
            val r = Random(seed); println(range.randomOrNull(r)); println(r.nextInt())
        }
        for (range in listOf('a'..'z', Char.MIN_VALUE..Char.MAX_VALUE, '\uFFFC'..'\uFFFF', 'a'..'a', 'z'..'a')) {
            val r = Random(seed); println(range.randomOrNull(r)?.code); println(r.nextInt())
        }
    }
    val r = SignedRangeCountingRandom()
    println((1..100).randomOrNull(r));println((1L..100L).randomOrNull(r));println(('a'..'z').randomOrNull(r));println(r.calls)
    for (invalid in listOf(false,true)) {
        for (block in listOf<() -> Any?>({ (1..100).randomOrNull(SignedRangeFailingRandom(invalid)) }, { (1L..100L).randomOrNull(SignedRangeFailingRandom(invalid)) }, { ('a'..'z').randomOrNull(SignedRangeFailingRandom(invalid)) })) {
            try { block(); println("accepted") } catch(e: IllegalStateException) { println(e.message) } catch(e: IllegalArgumentException) { println(e.message) }
        }
    }
}

private fun caseEdgeRangeRandomOrNullAndEmptyExceptions() {
    val r = Random(42)
    println((1..0).randomOrNull() == null)
    println((1..0).randomOrNull(r) == null)
    println((1L..0L).randomOrNull() == null)
    println((1L..0L).randomOrNull(r) == null)
    println(('b'..'a').randomOrNull() == null)
    println(('b'..'a').randomOrNull(r) == null)
    println((2u..1u).randomOrNull() == null)
    println((2u..1u).randomOrNull(r) == null)
    println((2uL..1uL).randomOrNull() == null)
    println((2uL..1uL).randomOrNull(r) == null)

    try {
        (1..0).random()
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty-int-caught")
    }

    try {
        ('b'..'a').random()
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty-char-caught")
    }

    try {
        (2u..1u).random()
    } catch (e: NoSuchElementException) {
        println("NoSuchElementException")
        println("empty-uint-caught")
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeWhile() {
    val visits = mutableListOf<UInt>()
    val source = uintArrayOf(UInt.MAX_VALUE, 2u, 0u, 3u)
    val prefix: List<UInt> = source.takeWhile(predicate = {
        visits.add(it)
        source[0] = 7u
        if (it == UInt.MAX_VALUE) source[1] = 9u
        it != 0u
    })
    val bytes: List<UByte> = ubyteArrayOf(255u).takeWhile { true }
    val shorts: List<UShort> = ushortArrayOf(65535u).takeWhile { false }
    val longs: List<ULong> = ulongArrayOf(ULong.MAX_VALUE, 2uL, 0uL).takeWhile { it != 0uL }
    println(visits.joinToString())
    println(prefix.joinToString())
    println(bytes.joinToString())
    println(shorts.size)
    println(longs.joinToString())
    println(uintArrayOf().takeWhile { false }.size)
    println(unsignedArrayTakeWhileNonLocal())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeWhileNonLocal(): String {
    uintArrayOf(1u).takeWhile { return "non-local" }
    return "missed"
}

private fun caseLongArraySequencePreservesWideElements() {
    val source = longArrayOf(1L, Long.MIN_VALUE)
    val sequence: Sequence<Long> = source.asSequence()
    source[0] = 50L
    val first = sequence.iterator()
    val second = sequence.iterator()
    println(first.next())
    println(second.next())
    println(first.next())
    println(second.next())
    println(sequence.toList().joinToString())
    println(longArrayOf().asSequence().iterator().hasNext())
}

private fun caseEdgeLongRangeFirstLastOrNull() {
    println((1L..5L).firstOrNull())
    println((1L..5L).lastOrNull())
    println((10L..1L).firstOrNull())
    println((10L..1L).lastOrNull())
}

private class ArrayLookupTraceValue(val id: Int, val label: String, val trace: StringBuilder) {
    override fun equals(other: Any?): Boolean {
        if (other !is ArrayLookupTraceValue) return false
        trace.append("$label>${other.label};")
        return id == other.id
    }
    override fun hashCode(): Int = id
}

private fun caseArrayIndexOfFirstShortCircuit() {
    val maze=arrayOf(charArrayOf('S','.'));println(maze.indexOfFirst { 'S' in it })

    val emptyCalls = intArrayOf(0)
    val emptyIndex = emptyArray<Int>().indexOfFirst { emptyCalls[0]++; true }
    println(emptyIndex)
    println(emptyCalls[0])

    val noMatchCalls = intArrayOf(0)
    val noMatchIndex = arrayOf(1, 2, 3).indexOfFirst { noMatchCalls[0]++; it == 4 }
    println(noMatchIndex)
    println(noMatchCalls[0])

    val firstCalls = intArrayOf(0)
    val firstIndex = arrayOf(4, 5, 6).indexOfFirst { firstCalls[0]++; it == 4 }
    println(firstIndex)
    println(firstCalls[0])

    val middleCalls = intArrayOf(0)
    val middleIndex = arrayOf(4, 5, 6).indexOfFirst { middleCalls[0]++; it == 5 }
    println(middleIndex)
    println(middleCalls[0])

    val lastCalls = intArrayOf(0)
    val lastIndex = arrayOf(4, 5, 6).indexOfFirst { lastCalls[0]++; it == 6 }
    println(lastIndex)
    println(lastCalls[0])

    val covariant: Array<out String> = arrayOf("a", "b")
    println(covariant.indexOfFirst { it == "b" })

    for (mode in 0..2) {
        for (id in listOf(2, 9)) {
            val trace = StringBuilder()
            val values: Array<ArrayLookupTraceValue> = arrayOf(
                ArrayLookupTraceValue(1, "a", trace), ArrayLookupTraceValue(2, "b", trace),
                ArrayLookupTraceValue(2, "c", trace), ArrayLookupTraceValue(3, "d", trace)
            )
            val needle = ArrayLookupTraceValue(id, "needle", trace)
            when (mode) {
                0 -> println(values.contains(needle))
                1 -> println(values.indexOf(needle))
                else -> println(values.lastIndexOf(needle))
            }
            println(trace.toString())
        }
    }
    val nullable = arrayOf<String?>(null, "a", null)
    println(nullable.contains(null))
    println(nullable.indexOf(null))
    println(nullable.lastIndexOf(null))
}

private fun caseEdgeProgressionConstructorsPureKotlin() {
    // Int until & rangeUntil
    val r1 = 1 until 5
    println("${r1.first}..${r1.last}")
    val r1u = 1..<5
    println("${r1u.first}..${r1u.last}")
    val r1Empty = 1 until Int.MIN_VALUE
    println(r1Empty.isEmpty())

    // Long until
    val r2 = 1L until 5L
    println("${r2.first}..${r2.last}")
    val r2Empty = 1L until Long.MIN_VALUE
    println(r2Empty.isEmpty())

    // Char until
    val r3 = 'a' until 'e'
    println("${r3.first}..${r3.last}")

    // Unsigned ranges & until
    val r4 = 1u..5u
    println("${r4.first}..${r4.last}")
    val r4u = 1u until 5u
    println("${r4u.first}..${r4u.last}")
    val r5 = 1uL..5uL
    println("${r5.first}..${r5.last}")
    val r5u = 1uL until 5uL
    println("${r5u.first}..${r5u.last}")

    // Step
    val s1 = (1..9) step 2
    println(s1.toList().joinToString(","))

    val s2 = (1L..10L) step 3L
    println(s2.toList().joinToString(","))

    val s3 = ('a'..'g') step 2
    println(s3.toList().joinToString(","))

    val s4 = (9 downTo 1) step 2
    println(s4.toList().joinToString(","))

    try {
        (1..5) step 0
        println("no exception")
    } catch (e: IllegalArgumentException) {
        println("IllegalArgumentException: ${e.message}")
    }
}

private fun primitiveArrayQuantifierNonLocalReturn(): String {
    intArrayOf(2, 4, 8).all { element ->
        if (element == 4) return "found:$element"
        true
    }
    return "miss"
}

private fun caseCollectionMemberRewriteRanges() {
    val empty = 4..1
    val nonEmpty = 1..4
    val unsignedEmpty = 4uL..1uL
    val unsignedNonEmpty = 1uL..4uL

    println(empty.isEmpty())
    println(nonEmpty.isEmpty())
    println(empty.count())
    println(nonEmpty.count())
    println(unsignedEmpty.isEmpty())
    println(unsignedNonEmpty.isEmpty())
    println(unsignedEmpty.count())
    println(unsignedNonEmpty.count())

    // Wide signed endpoints with a sparse progression: every count is
    // small enough for Int, but endpoint subtraction may exceed Int.MAX_VALUE.
    println(IntProgression.fromClosedRange(Int.MIN_VALUE, Int.MAX_VALUE, Int.MAX_VALUE).count())
    println(IntProgression.fromClosedRange(Int.MAX_VALUE, Int.MIN_VALUE, -Int.MAX_VALUE).count())
    println(IntProgression.fromClosedRange(Int.MIN_VALUE, Int.MAX_VALUE, 1073741824).count())
    println(IntProgression.fromClosedRange(Int.MAX_VALUE, Int.MIN_VALUE, -1073741824).count())
    println(IntProgression.fromClosedRange(Int.MIN_VALUE, 0, Int.MAX_VALUE).count())
    println(IntProgression.fromClosedRange(0, Int.MIN_VALUE, -Int.MAX_VALUE).count())
    println(IntProgression.fromClosedRange(Int.MIN_VALUE, Int.MAX_VALUE, 2147483646).count())
    println(IntProgression.fromClosedRange(Int.MAX_VALUE, Int.MIN_VALUE, -2147483646).count())
    println(IntProgression.fromClosedRange(1, 7, 2).count())
    println(IntProgression.fromClosedRange(7, 1, -2).count())
    println(IntProgression.fromClosedRange(5, 1, 2).count())
    println(IntProgression.fromClosedRange(Int.MIN_VALUE, Int.MIN_VALUE, 1).count())
}

fun compareUInts(a: UInt, b: UInt) = a compareTo b
fun compareULongs(a: ULong, b: ULong) = a compareTo b

private fun kuu2320Box(): String {
    if (compareUInts(0u, 1u) != -1) return "Fail 1"
    if (compareULongs(0u, 1u) != -1) return "Fail 2"
    return "OK"
}

private class InfixOrdered(val value: Int): Comparable<InfixOrdered> {
    override fun compareTo(other: InfixOrdered): Int =
        if (value < other.value) -1 else if (value > other.value) 1 else 0
}
private class InfixExplicit {
    infix fun compareTo(other: InfixExplicit): Int = 42
}
private fun <T: Comparable<T>> declaredInfixCompare(a: T, b: T): Int = a compareTo b
private fun caseDeclaredComparableInfix() {
    val b: Byte = 1
    val bb: Byte = 3
    val s: Short = 1
    val ss: Short = 3
    val ub: UByte = 1u
    val ubb: UByte = 3u
    val us: UShort = 1u
    val uss: UShort = 3u
    println(b compareTo bb)
    println(s compareTo ss)
    println(1 compareTo 3)
    println(1L compareTo 3L)
    println(1f compareTo 3f)
    println(1.0 compareTo 3.0)
    println(ub compareTo ubb)
    println(us compareTo uss)
    println(1u compareTo 3u)
    println(1uL compareTo 3uL)
    println("a" compareTo "b")
    println(InfixOrdered(2) compareTo InfixOrdered(1))
    println(declaredInfixCompare(InfixOrdered(1), InfixOrdered(2)))
    println(InfixExplicit() compareTo InfixExplicit())
}

private fun caseBundledUnsignedInfixCompareTo() {
    println(0u compareTo 1u)
    println(0uL compareTo 1uL)
    println(kuu2320Box())
    caseDeclaredComparableInfix()
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseBundledUnsignedMemberCompareToAndUIntArrayMax() {
    println(1u.compareTo(2u))
    println(1uL.compareTo(2uL))
    println(1.toUByte().compareTo(2.toUByte()))
    println(1.toUShort().compareTo(2.toUShort()))
    println(1u < 2u)
    println(uintArrayOf(1u, 2u).max())
    println(uintArrayOf(1u, 2u).min())
}

private fun primitiveArrayIndexedFilterNonLocalReturn(): String {
    intArrayOf(2, 4, 8).filterIndexed { index, element ->
        if (element == 4) return "$index:$element"
        true
    }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropLastWhile() {
    val visits = mutableListOf<UInt>()
    val retained: List<UInt> = uintArrayOf(UInt.MAX_VALUE, 1u, 2u, 4u).dropLastWhile(predicate = {
        visits.add(it)
        it > 1u
    })
    val bytes: List<UByte> = ubyteArrayOf(255u).dropLastWhile { false }
    val shorts: List<UShort> = ushortArrayOf(65535u).dropLastWhile { true }
    val longs: List<ULong> = ulongArrayOf(ULong.MAX_VALUE, 2uL, 0uL).dropLastWhile { it == 0uL }
    println(visits.joinToString())
    println(retained.joinToString())
    println(bytes.joinToString())
    println(shorts.size)
    println(longs.joinToString())
    println(uintArrayOf().dropLastWhile { false }.size)
    println(unsignedArrayDropLastWhileNonLocal())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayDropLastWhileNonLocal(): String {
    uintArrayOf(1u).dropLastWhile { return "non-local" }
    return "missed"
}

private fun caseArtifactRangeHOFDoesNotUseSameNamedMutableMapIteratorFromArtifact() {
    println((1..5).reduce { acc, value -> acc + value })
    println((1..5).reduceIndexed { index, acc, value -> acc + index * value })
}


private class UnsignedZipTracingIterable(val log: StringBuilder, val fail: String = "") : Iterable<String> {
    private fun event(e: String) {
        log.append(e).append(";")
        if (e == fail) throw IllegalStateException(e)
    }
    override fun iterator(): Iterator<String> {
        event("iterator")
        return object : Iterator<String> {
            private var i = 0
            override fun hasNext(): Boolean {
                event("has:$i")
                return i < 2
            }
            override fun next(): String {
                event("next:$i")
                return (i++).toString()
            }
        }
    }
}

private class UnsignedZipTracingCollection(val log: StringBuilder, val badSize: Boolean) : Collection<String> {
    override val size: Int
        get() {
            log.append("size;")
            if (badSize) throw IllegalStateException("size")
            return 2
        }
    override fun iterator(): Iterator<String> = UnsignedZipTracingIterable(log).iterator()
    override fun isEmpty(): Boolean = false
    override fun contains(element: String): Boolean = false
    override fun containsAll(elements: Collection<String>): Boolean = false
}

private fun unsignedZipObserve(label: String, a: ULongArray, other: Iterable<String>, log: StringBuilder) {
    val result = try {
        a.zip(other) { x, y -> log.append("transform:$y;"); "$x/$y" }.toString()
    } catch (e: IllegalStateException) {
        "caught:${e.message}"
    }
    println("$label=$result | $log")
}
private fun caseUnsignedZipIterable() {
    val values: Iterable<String?> = listOf(null, "two")
    println(ubyteArrayOf(255u) zip values)
    println(ushortArrayOf(65535u) zip values)
    println(uintArrayOf(UInt.MAX_VALUE) zip values)
    println(ulongArrayOf(ULong.MAX_VALUE) zip values)
    println(ubyteArrayOf(255u).zip(values) { a, b -> "$a/$b" })
    println(ushortArrayOf(65535u).zip(values) { a, b -> "$a/$b" })
    println(uintArrayOf(UInt.MAX_VALUE).zip(values) { a, b -> "$a/$b" })
    val a = ulongArrayOf(ULong.MAX_VALUE)
    for (failure in arrayOf("", "iterator", "has:0", "next:0", "has:1", "next:1")) {
        val log = StringBuilder()
        unsignedZipObserve("iterable[$failure]", a, UnsignedZipTracingIterable(log, failure), log)
    }
    val log1 = StringBuilder()
    unsignedZipObserve("empty plain", ulongArrayOf(), UnsignedZipTracingIterable(log1), log1)
    val log2 = StringBuilder()
    unsignedZipObserve("nonempty collection", a, UnsignedZipTracingCollection(log2, false), log2)
    val log3 = StringBuilder()
    unsignedZipObserve("throw collection size", a, UnsignedZipTracingCollection(log3, true), log3)
    val log4 = StringBuilder()
    unsignedZipObserve("empty throw collection size", ulongArrayOf(), UnsignedZipTracingCollection(log4, true), log4)
}

private fun caseUnsignedArrayByThrowing() {
    println(ubyteArrayOf(250u, 2u, 3u).maxBy { it.toInt() % 2 })
    println(ushortArrayOf(65000u, 1u, 2u).minBy { it.toInt() % 2 })
    println(uintArrayOf(UInt.MAX_VALUE, 1u).maxBy { "tie" })
    println(ulongArrayOf(ULong.MAX_VALUE, 1u).minBy { 1 })
    println(ubyteArrayOf(250u, 1u).minBy { it.toInt() })
    println(ushortArrayOf(1u, 65535u).maxBy { it.toInt() })
    println(uintArrayOf(1u, UInt.MAX_VALUE).minBy { if (it == UInt.MAX_VALUE) -0.0 else 0.0 })
    println(ulongArrayOf(1u, ULong.MAX_VALUE).maxBy { if (it == ULong.MAX_VALUE) Double.NaN else 1.0 })
    println(ulongArrayOf(ULong.MAX_VALUE, 1u).minBy { if (it == ULong.MAX_VALUE) Float.NaN else 1.0f })

    var calls = 0
    println(ulongArrayOf(ULong.MAX_VALUE).maxBy { calls++; 0 })
    try {
        ulongArrayOf().minBy { calls++; 0 }
        println("missing minBy exception")
    } catch (e: NoSuchElementException) {
        println("empty minBy: ${e.message}")
    }
    try {
        uintArrayOf().maxBy { calls++; 0 }
        println("missing maxBy exception")
    } catch (e: NoSuchElementException) {
        println("empty maxBy: ${e.message}")
    }
    println(calls)
    try {
        ulongArrayOf(1uL, 2uL).maxBy { if (it == 2uL) throw IllegalArgumentException("selector") else 0 }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(unsignedArrayByNonLocal())
}

private fun unsignedArrayByNonLocal(): String {
    ulongArrayOf(1uL, 2uL).minBy { if (it == 2uL) return "nonlocal" else 0 }
    return "missing nonlocal"
}

private class UnsignedExtremumKey(val rank: Int) : Comparable<UnsignedExtremumKey> {
    override fun compareTo(other: UnsignedExtremumKey): Int = rank.compareTo(other.rank)
}

private fun caseUnsignedArrayByOrNull() {
    println(ubyteArrayOf(1u, 250u, 2u).maxByOrNull { it.toInt() % 3 })
    println(ushortArrayOf(1u, 65000u, 2u).minByOrNull { it.toInt() % 3 })
    println(uintArrayOf(UInt.MAX_VALUE, 1u, 2u).maxByOrNull { "same" })
    println(ulongArrayOf(ULong.MAX_VALUE, 1u, 9223372036854775808uL).minByOrNull { UnsignedExtremumKey(0) })
    println(ubyteArrayOf(250u, 1u).minByOrNull { it.toInt() })
    println(ushortArrayOf(1u, 65535u).maxByOrNull { it.toInt() })
    println(uintArrayOf(1u, UInt.MAX_VALUE).minByOrNull { if (it == UInt.MAX_VALUE) "a" else "z" })
    println(ulongArrayOf(1u, ULong.MAX_VALUE).maxByOrNull { UnsignedExtremumKey(if (it == ULong.MAX_VALUE) 2 else 1) })

    var calls = 0
    println(ulongArrayOf().maxByOrNull { calls++; 1 })
    println(ulongArrayOf(ULong.MAX_VALUE).minByOrNull { calls++; 1 })
    println(calls)
    val source = ulongArrayOf(3u, 4u, 5u)
    val events = StringBuilder()
    val winner = source.maxByOrNull {
        events.append(it.toString()).append(",")
        if (it == 3uL) source[2] = ULong.MAX_VALUE
        UnsignedExtremumKey(if (it == ULong.MAX_VALUE) 1 else 0)
    }
    println(winner)
    println(events.toString())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeLastWhile() {
    val visits = mutableListOf<UInt>()
    val suffix: List<UInt> = uintArrayOf(3u, 1u, 2u, 4u).takeLastWhile(predicate = {
        visits.add(it)
        it > 1u
    })
    println(visits.joinToString())
    println(suffix.joinToString())
    println(ubyteArrayOf(1u, 255u).takeLastWhile { true }.joinToString())
    println(ushortArrayOf(65535u).takeLastWhile { false }.size)
    println(ulongArrayOf(0uL, ULong.MAX_VALUE).takeLastWhile { it != 0uL }.joinToString())
    println(uintArrayOf().takeLastWhile { false }.size)
    println(unsignedArrayTakeLastWhileNonLocal())
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedArrayTakeLastWhileNonLocal(): String {
    uintArrayOf(1u).takeLastWhile { return "non-local" }
    return "missed"
}

private fun readonlyVarargArraySearch(vararg values: String) {
    println(values.indexOf("present"))
    println(values.lastIndexOf("present"))
    println(values.find { it == "missing" })
    println(values.findLast { it.startsWith("pre") })
    println(values.first { it.startsWith("pre") })
    println(values.any { it == "present" })
    println(values.all { it == "present" })
}

private fun nativePrimitiveArrayFindExit(input: IntArray): Int {
    input.find { if (it > 0) return it; false }
    return -1
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun nativePrimitiveArrayFindLastExit(input: ULongArray): ULong? {
    input.findLast { if (it > 0uL) return it; false }
    return null
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayFindInlineReturns() {
    println(nativePrimitiveArrayFindExit(intArrayOf(-4, 3, 7)))
    println(nativePrimitiveArrayFindExit(intArrayOf(-4, 0)))
    println(nativePrimitiveArrayFindLastExit(ulongArrayOf(1uL, ULong.MAX_VALUE, 0uL)))
    println(nativePrimitiveArrayFindLastExit(ulongArrayOf(0uL)))

    fun escapeObjectArray(values: Array<String?>, mode: Int, seen: MutableList<String?>): String {
        when (mode) {
            0 -> values.find { seen.add(it); if (it == "stop") return "exit"; false }
            1 -> values.findLast { seen.add(it); if (it == "stop") return "exit"; false }
            2 -> values.first { seen.add(it); if (it == "stop") return "exit"; false }
            3 -> values.firstOrNull { seen.add(it); if (it == "stop") return "exit"; false }
            4 -> values.last { seen.add(it); if (it == "stop") return "exit"; false }
            else -> values.lastOrNull { seen.add(it); if (it == "stop") return "exit"; false }
        }
        return "miss"
    }
    for (mode in 0..5) {
        for (items in listOf(emptyArray<String?>(), arrayOf<String?>(null, "other"), arrayOf<String?>("left", "stop", "right"))) {
            val seen = mutableListOf<String?>()
            try {
                println(escapeObjectArray(items, mode, seen))
            } catch (e: NoSuchElementException) {
                println(e.message)
            }
            println(seen)
        }
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedEndpointNonLocalReturns(): String {
    val values = ulongArrayOf(0uL, ULong.MAX_VALUE)
    values.firstOrNull(predicate = { if (it != 0uL) return "first:$it"; false })
    return "miss"
}

private fun primitiveArrayIndexedFoldNonLocalReturn(): String {
    intArrayOf(2, 4, 8).foldIndexed("") { index, acc, element ->
        if (element == 4) return "$index:$acc"
        "$acc$element"
    }
    return "miss"
}

private fun caseNullableReferenceArrayEmptiness() {
    fun summarize(value: Array<out Number>?) {
        println(value.isNullOrEmpty().toString())
        if (!value.isNullOrEmpty()) println(value.size.toString())
    }
    summarize(null)
    summarize(emptyArray<Int>())
    summarize(arrayOf(1, 2))
}

private class Score(val value: Int) : Comparable<Score> {
    override fun compareTo(other: Score): Int = value.compareTo(other.value)
}

private fun catchesIllegalArgument(action: () -> Unit): Boolean {
    return try {
        action()
        false
    } catch (e: IllegalArgumentException) {
        true
    }
}

private fun caseMigratedComparableCoercion() {
    println(Score(5).coerceIn(null, Score(3)).value)
    println(Score(5).coerceIn(Score(7), null).value)
    println(Score(5).coerceIn(null, null).value)
    println(Score(5).coerceIn(Score(1), Score(10)).value)
    println(catchesIllegalArgument { Score(5).coerceIn(Score(10), Score(1)) })

    println(9.9.coerceIn(1.0..10.0))
    println(0.0.coerceIn(1.0..10.0))
    println(10.0.coerceIn(1.0..10.0))
    println(Double.NaN.coerceIn(1.0..10.0).isNaN())
    println(catchesIllegalArgument { 9.9.coerceIn(1.0..Double.NaN) })
    println(catchesIllegalArgument { 9.9.coerceIn(10.0..1.0) })
    println(0.0f.coerceIn(1.0f..10.0f))
    println(Float.NaN.coerceIn(1.0f..10.0f).isNaN())
    println(catchesIllegalArgument { 9.9f.coerceIn(1.0f..Float.NaN) })
    println(catchesIllegalArgument { 9.9f.coerceIn(10.0f..1.0f) })
    println((-2).coerceIn(0, 9))
    println(12L.coerceIn(0L..9L))
    println(9.9.coerceAtMost(4.0))
    println((-2f).coerceAtLeast(0f))
    println(12.toByte().coerceIn(0.toByte(), 9.toByte()))
    println((-2).toShort().coerceAtLeast(0.toShort()))
    println(255u.toUByte().coerceAtMost(9u.toUByte()))
    println(65535u.toUShort().coerceIn(0u.toUShort(), 9u.toUShort()))
    println(UInt.MAX_VALUE.coerceIn(0u..9u))
    println(ULong.MAX_VALUE.coerceIn(0uL..9uL))
    println(Double.NaN.coerceIn(0.0, 9.0).isNaN())
    println(catchesIllegalArgument { 3.coerceIn(9, 0) })
    println(catchesIllegalArgument { 3u.coerceIn(9u..0u) })
}

private fun caseFixtureStdlibKsp848FloatarrayConstructor() {
    val sizeOnly = FloatArray(3)
    println(sizeOnly.size)
    println(sizeOnly[0])

    val initialized = FloatArray(4) { index ->
        when (index) {
            0 -> 1.5f
            1 -> 2.5f
            2 -> -3.5f
            else -> 4.5f
        }
    }
    println(initialized.size)
    println(initialized[0])
    println(initialized[3])
    println(FloatArray(0) { 42.0f }.size)

    try {
        FloatArray(-1)
        println("no throw")
    } catch (e: NegativeArraySizeException) {
        println("negative-size=${e.message}")
    }

    try {
        FloatArray(-2) { it * 1.0f }
        println("no throw")
    } catch (e: NegativeArraySizeException) {
        println("negative-init-size=${e.message}")
    }
}

private fun fixtureUShortShow(label: String, value: UShort) {
    println("$label=$value")
    val boxed: Any = value
    println("$label-is=${boxed is UShort}")
    println("$label-boxed=${(boxed as UShort).toInt()}")
}

@Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
private fun caseFixtureStdlibKsp912UshortConstructor() {
    fixtureUShortShow("zero", UShort(0.toShort()))
    fixtureUShortShow("max", UShort(Short.MAX_VALUE.toShort()))
    fixtureUShortShow("minusOne", UShort((-1).toShort()))
    fixtureUShortShow("min", UShort(Short.MIN_VALUE.toShort()))

    val inferred = UShort(0.toShort())
    val typed: UShort = UShort((-1).toShort())
    println("inferred=$inferred typed=$typed")
}

private fun caseArrayGroupByTo() {
    val xs: Array<out String?> = arrayOf("aa", null, "b", "ac")
    val d = linkedMapOf<Int?, MutableList<String?>>(2 to mutableListOf("seed"))
    val key: (String?) -> Int? = { it?.length }
    val same = xs.groupByTo(destination = d, keySelector = key)
    println(same === d)
    println(same)
    println(xs.groupByTo(mutableMapOf(), key))
    println(xs.groupByTo(destination = mutableMapOf<Any?, MutableList<Int?>>(), keySelector = key) { it?.length })
    val absent: Array<out String?>? = null
    println(absent?.groupByTo(mutableMapOf(), key))
    val source: Array<out Int?> = arrayOf(1, null, 2)
    val partial = mutableMapOf<Int, MutableList<Int?>>()
    try {
        source.groupByTo(partial, { 0 }, { value ->
            if (value == 1) error("array group value stop")
            value
        })
    } catch (e: IllegalStateException) { println(e.message) }
    println(partial)
    class ObjectArrayGroupingTraceMap(
        val trace: MutableList<String>, val failure: String?, seeded: Boolean
    ) : AbstractMutableMap<Int, MutableList<Int?>>() {
        private val backing = mutableMapOf<Int, MutableList<Int?>>()
        init { if (seeded) backing.put(0, mutableListOf<Int?>(9)) }
        override val entries: MutableSet<MutableMap.MutableEntry<Int, MutableList<Int?>>> get() = backing.entries
        override fun get(key: Int): MutableList<Int?>? {
            trace.add("G$key")
            if (failure == "get") error("array group get stop")
            return backing[key]
        }
        override fun put(key: Int, value: MutableList<Int?>): MutableList<Int?>? {
            trace.add("P$key:${value.size}")
            if (failure == "put") error("array group put stop")
            return backing.put(key, value)
        }
    }
    for (transformed in listOf(false, true)) {
        for (seeded in listOf(false, true)) {
            for (failure in listOf(null, "key", "get", "put", "value")) {
                val trace = mutableListOf<String>()
                val dest = ObjectArrayGroupingTraceMap(trace, failure, seeded)
                fun groupKey(value: Int?): Int {
                    trace.add("K$value")
                    if (failure == "key") error("array group key stop")
                    return 0
                }
                fun valueTransform(value: Int?): Int? {
                    trace.add("V$value")
                    if (failure == "value") error("array group value stop")
                    return value?.times(2)
                }
                try {
                    val returned = if (transformed) source.groupByTo(dest, { groupKey(it) }, { valueTransform(it) })
                        else source.groupByTo(dest) { groupKey(it) }
                    println(returned === dest)
                } catch (e: IllegalStateException) { println(e.message) }
                println(dest.entries.map { "${it.key}:${it.value}" })
                println(trace)
            }
        }
    }
}

private fun caseSignedExplicitRangeRandom() {
    for(seed in listOf(0,42,-17)){
        for(range in listOf(1..100, -100..100, Int.MIN_VALUE..Int.MAX_VALUE, (Int.MAX_VALUE-3)..Int.MAX_VALUE, Int.MIN_VALUE..(Int.MIN_VALUE+3), Int.MAX_VALUE..Int.MAX_VALUE)){
            val r=Random(seed); println(range.random(r)); println(r.nextInt())
        }
        for(range in listOf(1L..100L, -100L..100L, Long.MIN_VALUE..Long.MAX_VALUE, (Long.MAX_VALUE-3)..Long.MAX_VALUE, Long.MIN_VALUE..(Long.MIN_VALUE+3), Long.MAX_VALUE..Long.MAX_VALUE)){
            val r=Random(seed); println(range.random(r)); println(r.nextInt())
        }
        for(range in listOf('a'..'z', Char.MIN_VALUE..Char.MAX_VALUE, '\uFFFC'..Char.MAX_VALUE, Char.MIN_VALUE..'\u0003', Char.MAX_VALUE..Char.MAX_VALUE)){
            val r=Random(seed); println(range.random(r).code); println(r.nextInt())
        }
    }
    val r=SignedRangeCountingRandom()
    println((1..100).random(r)); println((1L..100L).random(r)); println(('a'..'z').random(r)); println(r.calls)
    for(block in listOf<() -> Any>({ (5..3).random(r) }, { (5L..3L).random(r) }, { ('z'..'a').random(r) })){
        try { block(); println("accepted") } catch(e: NoSuchElementException){println("empty:" + e.message)}
    }
    println(r.calls)
    for(invalid in listOf(false,true)) {
        for(block in listOf<() -> Any>({ (1..100).random(SignedRangeFailingRandom(invalid)) }, { (1L..100L).random(SignedRangeFailingRandom(invalid)) }, { ('a'..'z').random(SignedRangeFailingRandom(invalid)) })){
            try { block(); println("accepted") } catch(e: IllegalStateException){println("state:" + e.message)} catch(e: IllegalArgumentException){println("arg:" + e.message)} catch(e: NoSuchElementException){println("empty:" + e.message)}
        }
    }
}

private class DeepEqualsThrowingElement {
    override fun equals(other: Any?): Boolean { throw IllegalStateException("deep equals callback") }
    override fun hashCode(): Int = 1
}

private class DeepEqualsNullElement {
    override fun equals(other: Any?): Boolean = other == null
    override fun hashCode(): Int = 0
}

private fun caseDeepEqualsCheckedElement() {
    val left = arrayOf(arrayOf<Any?>(DeepEqualsThrowingElement()))
    for (right in listOf(arrayOf(arrayOf<Any?>(DeepEqualsThrowingElement())), arrayOf(arrayOf<Any?>(null)))) {
        try {
            println(left.contentDeepEquals(right))
        } catch (e: IllegalStateException) {
            println(e.message)
        }
    }
    println(left.contentDeepEquals(left))
    println(arrayOf(arrayOf<Any?>(DeepEqualsNullElement())).contentDeepEquals(arrayOf(arrayOf<Any?>(null))))
}

// KUU-1891: object Array keeps original indices while discarding null results.

private class Start(val x: Int, val y: Int) {
    override fun toString(): String = "$x:$y"
}

private fun nonLocalReturn(): Int {
    arrayOf("skip", "hit").mapIndexedNotNull { index, value ->
        if (value == "hit") return index
        null
    }
    return -1
}

fun Array<Int>.mapIndexedNotNull(value: String): String = value

private fun caseArrayMapIndexedNotNull() {
    println(arrayOf(charArrayOf('.'),charArrayOf('S')).mapIndexedNotNull { y,row -> if('S' in row)y else null })

    val rows = arrayOf(charArrayOf('.'), charArrayOf('S'), charArrayOf('.'), charArrayOf('S'))
    val starts: List<Start> = rows.mapIndexedNotNull { y, row ->
        if ('S' in row) Start(row.indexOf('S'), y) else null
    }
    println(starts)

    val visits = mutableListOf<String>()
    val projected: Array<out String?> = arrayOf(null, "a", null, "bb")
    val words: List<String> = projected.mapIndexedNotNull { index, value ->
        visits.add("$index:$value")
        if (value != null) "$index:$value" else null
    }
    println(words)
    println(visits)

    val flags: List<Boolean> = arrayOf(0, 1, 2).mapIndexedNotNull { index, value ->
        if (index != 1) value == 2 else null
    }
    println(flags)
    println(arrayOf(0, 10, 20).mapIndexedNotNull { index, value -> if (index != 1) value else null })

    val allNull: List<Int> = arrayOf("a", "b").mapIndexedNotNull { _, _ -> null }
    println(allNull)
    var emptyCalls = 0
    val empty: List<String> = emptyArray<Int>().mapIndexedNotNull { _, _ ->
        emptyCalls++
        "unexpected"
    }
    println(empty)
    println(emptyCalls)

    val live = arrayOf(1, 2, 3)
    println(live.mapIndexedNotNull { index, value ->
        if (index == 0) live[1] = 9
        if (index == 2) null else value
    })
    val callback: (Int, Int) -> String? = { index, value ->
        if (value % 2 == 0) "$index:$value" else null
    }
    println(arrayOf(1, 2, 3, 4).mapIndexedNotNull(transform = callback))
    println(arrayOf(1).mapIndexedNotNull("user"))
    println(nonLocalReturn())

    var throwingVisits = 0
    try {
        arrayOf(1, 2, 3).mapIndexedNotNull { index, value ->
            throwingVisits++
            if (index == 1) throw IllegalStateException("stop")
            value
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(throwingVisits)

    println(listOf(1, 2).mapIndexedNotNull { index, value -> if (index == 0) null else value })
    println("ab".mapIndexedNotNull { index, value -> if (index == 0) null else value })
    println(sequenceOf(1, 2).mapIndexedNotNull { index, value -> if (index == 0) null else value }.toList())
}

fun main() {
    println("[array_map_indexed_not_null]")
    caseArrayMapIndexedNotNull()
    println("[array_require_no_nulls]")
    caseArrayRequireNoNulls()
    println("[shared_array_filter_is_instance]")
    caseSharedArrayFilterIsInstance()
    println("[array_add_all_live_bulk_view]")
    caseArrayAddAllLiveBulkView()
    println("[array_group_by_to]")
    caseArrayGroupByTo()
    println("[stdlib_ksp848_floatarray_constructor]")
    caseFixtureStdlibKsp848FloatarrayConstructor()
    println("[stdlib_ksp912_ushort_constructor]")
    caseFixtureStdlibKsp912UshortConstructor()
    println("[migrated_comparable_coercion]")
    caseMigratedComparableCoercion()

    println("[unsigned_array_take_last_while]")
    unsignedArrayTakeLastWhile()
    println("[nullable_reference_array_emptiness]")
    caseNullableReferenceArrayEmptiness()
    println("[readonly_vararg_array_search]")
    readonlyVarargArraySearch("present", "other", "present", "prefix")
    println("[unsigned_array_predicate_endpoint_non_local_return]")
    println(caseUnsignedEndpointNonLocalReturns())
    println("[primitive_array_indexed_fold_inline_return]")
    println(primitiveArrayIndexedFoldNonLocalReturn())
    println("[primitive_array_find_inline_returns]")
    casePrimitiveArrayFindInlineReturns()
    println("[kuu1383_primitive_array_missing_extensions]")
    case_kuu1383_primitive_array_missing_extensions()
    println("[array_index_of_first_short_circuit]")
    caseArrayIndexOfFirstShortCircuit()
    println("[artifact_range_hof_reduce]")
    caseArtifactRangeHOFDoesNotUseSameNamedMutableMapIteratorFromArtifact()
    println("[bundled_unsigned_infix]")
    caseBundledUnsignedInfixCompareTo()
    println("[bundled_unsigned_member]")
    caseBundledUnsignedMemberCompareToAndUIntArrayMax()
    println("[primitive_array_indexed_filter_inline_return]")
    println(primitiveArrayIndexedFilterNonLocalReturn())
    println("[collection_member_rewrite_ranges]")
    caseCollectionMemberRewriteRanges()
    println("[primitive_array_quantifier_inline_return]")
    println(primitiveArrayQuantifierNonLocalReturn())
    println("[unsigned_array_drop_last_while]")
    unsignedArrayDropLastWhile()
    println("[migrated_uint_range_hof_execution]")
    caseMigratedUIntRangeHOFExecution()
    println("[primitive_array_reduce_inline_return]")
    println(primitiveArrayReduceNonLocalReturn())
    println("[unsigned_array_take_while]")
    unsignedArrayTakeWhile()
    println("[ksp1307_ulong_progression_constructor]")
    caseKsp1307ULongProgressionConstructor()
    println("[migrated_ulong_range_hof_execution]")
    caseMigratedULongRangeHOFExecution()
    println("[unsigned_array_drop_while]")
    unsignedArrayDropWhile()
    println("[migrated_long_range_hof_execution]")
    caseMigratedLongRangeHOFExecution()
    println("[unsigned_array_reduce_right_or_null]")
    unsignedArrayReduceRightOrNull()
    println("[migrated_uint_range_map_filter_hof_execution]")
    caseMigratedUIntRangeMapFilterHOFExecution()
    println("[unsigned_array_reduce_right_indexed_or_null]")
    unsignedArrayReduceRightIndexedOrNull()
    println("[migrated_uint_range_iterator_step_and_windowing_execution]")
    caseMigratedUIntRangeIteratorStepAndWindowingExecution()
    println("[migrated_ulong_range_iterator_step_and_windowing_execution]")
    caseMigratedULongRangeIteratorStepAndWindowingExecution()
    println("[migrated_ulong_range_step_near_max_value_does_not_wrap]")
    caseMigratedULongRangeStepNearMaxValueDoesNotWrap()
    println("[ksp1286_long_progression_endpoints]")
    caseKsp1286LongProgressionEndpoints()
    println("[ksp1289_uint_progression_endpoints]")
    caseKsp1289UIntProgressionEndpoints()
    println("[ksp1291_ulong_progression_endpoints]")
    caseKsp1291ULongProgressionEndpoints()
    println("[migrated_range_property_reads_and_explicit_extrema_have_distinct_semantics]")
    caseMigratedRangePropertyReadsAndExplicitExtremaHaveDistinctSemantics()
    println("[migrated_empty_range_first_last_throw_no_such_element_exception]")
    caseMigratedEmptyRangeFirstLastThrowNoSuchElementException()
    println("[migrated_char_and_long_range_windowed_execution]")
    caseMigratedCharAndLongRangeWindowedExecution()
    println("[migrated_int_range_windowed_named_partial_windows_uses_default_step]")
    caseMigratedIntRangeWindowedNamedPartialWindowsUsesDefaultStep()
    println("[array_is_array_of_matches_component_assignability]")
    caseArrayIsArrayOfMatchesComponentAssignability()
    println("[list_sum_of_with_unsigned_selector_executes_through_bundled_kotlin]")
    caseListSumOfWithUnsignedSelectorExecutesThroughBundledKotlin()
    println("[list_sum_on_non_int_element_types_executes_through_bundled_kotlin]")
    caseListSumOnNonIntElementTypesExecutesThroughBundledKotlin()
    println("[unsigned_array_comparator_selector_extrema]")
    caseUnsignedArrayComparatorSelectorExtrema()
    println("[unsigned_array_copy_conversions]")
    caseUnsignedArrayCopyConversions()
    println("[println_char_array_prints_contents]")
    casePrintlnCharArrayPrintsContents()
    println("[char_array_constructors_execute_with_expected_contents]")
    caseCharArrayConstructorsExecuteWithExpectedContents()
    println("[edge_primitive_array_zero_init]")
    caseEdgePrimitiveArrayZeroInit()
    println("[edge_primitive_array_size_zero]")
    caseEdgePrimitiveArraySizeZero()
    println("[edge_primitive_array_factory_vs_zero_init]")
    caseEdgePrimitiveArrayFactoryVsZeroInit()
    println("[source_backed_primitive_array_factory_varargs]")
    caseSourceBackedPrimitiveArrayFactoryVarargs()
    println("[edge_primitive_array_multiple_types]")
    caseEdgePrimitiveArrayMultipleTypes()
    println("[edge_uint_array_factory_and_access]")
    caseEdgeUIntArrayFactoryAndAccess()
    println("[edge_unsigned_array_size_to_list_copy_and_as_list_view]")
    caseEdgeUnsignedArraySizeToListCopyAndAsListView()
    println("[edge_unsigned_primitive_array_copy_of_range]")
    caseEdgeUnsignedPrimitiveArrayCopyOfRange()
    println("[edge_array_reversed_array_overloads]")
    caseEdgeArrayReversedArrayOverloads()
    println("[array_sort_reverse_contracts]")
    caseArraySortReverseContracts()
    println("[edge_array_in_place_sorting_and_destructuring]")
    caseEdgeArrayInPlaceSortingAndDestructuring()
    println("[kuu3055_java_util_arrays]")
    caseKuu3055JavaUtilArrays()
    println("[edge_array_sorted_array_overloads]")
    caseEdgeArraySortedArrayOverloads()
    println("[edge_array_sorted_array_descending_overloads]")
    caseEdgeArraySortedArrayDescendingOverloads()
    println("[edge_array_copy_into_overloads]")
    caseEdgeArrayCopyIntoOverloads()
    println("[edge_array_edge_cases]")
    caseEdgeArrayEdgeCases()
    println("[edge_array_binary_search_comparator]")
    caseEdgeArrayBinarySearchComparator()
    println("[edge_array_copy_of_range_boundary]")
    caseEdgeArrayCopyOfRangeBoundary()
    println("[edge_array_clone_shallow_and_kinds]")
    caseEdgeArrayCloneShallowAndKinds()
    println("[edge_floating_point_array_to_string]")
    caseEdgeFloatingPointArrayToString()
    println("[uint_array_view_signed_print]")
    caseUIntArrayViewSignedPrint()
    println("[unsigned_array_to_string]")
    caseUnsignedArrayToString()
    println("[edge_data_class_array_property_to_string]")
    caseEdgeDataClassArrayPropertyToString()
    println("[edge_array_copy_contract_boundaries_and_overlap]")
    caseEdgeArrayCopyContractBoundariesAndOverlap()
    println("[edge_array_sorted_array_with]")
    caseEdgeArraySortedArrayWith()
    println("[readonly_array_sorted_copy]")
    readonlyArraySortedCopy()
    println("[edge_array_of_nulls]")
    caseEdgeArrayOfNulls()
    println("[edge_array_first_not_null_of_or_null]")
    caseEdgeArrayFirstNotNullOfOrNull()
    println("[edge_array_of_boxes_primitives]")
    caseEdgeArrayOfBoxesPrimitives()
    println("[array_sequence_observes_array_changes]")
    caseArraySequenceObservesArrayChanges()
    println("[edge_array_map_filter]")
    caseEdgeArrayMapFilter()
    println("[primitive_array_scan_indexed_day11]")
    casePrimitiveArrayScanIndexedDay11()
    println("[array_unzip_order_and_nullable_entries]")
    caseArrayUnzipKeepsOrderAndNullableEntries()
    println("[edge_array_for_each]")
    caseEdgeArrayForEach()
    println("[edge_array_fold_reduce]")
    caseEdgeArrayFoldReduce()
    println("[array_hof_completeness]")
    caseArrayHOFCompleteness()
    println("[edge_array_find]")
    caseEdgeArrayFind()
    println("[edge_array_any_all_none]")
    caseEdgeArrayAnyAllNone()
    println("[kuu2068_java_objects_deep_equals]")
    caseKuu2068JavaObjectsDeepEquals()
    println("[edge_unsigned_array_views_deep]")
    caseEdgeUnsignedArrayViewsDeep()
    println("[edge_floating_point_array_to_string_special_values]")
    caseEdgeFloatingPointArrayToStringSpecialValues()
    println("[edge_array_slice_array_overloads]")
    caseEdgeArraySliceArrayOverloads()
    println("[edge_signed_array_view_conversions_from_unsigned_arrays]")
    caseEdgeSignedArrayViewConversionsFromUnsignedArrays()
    println("[edge_unsigned_array_view_conversions]")
    caseEdgeUnsignedArrayViewConversions()
    println("[edge_ulong_array_constructor_semantics]")
    caseEdgeULongArrayConstructorSemantics()
    println("[unsigned_array_get_or_else]")
    caseUnsignedArrayGetOrElse()
    println("[edge_unsigned_collection_to_primitive_array_conversions]")
    caseEdgeUnsignedCollectionToPrimitiveArrayConversions()
    println("[edge_primitive_array_fill]")
    caseEdgePrimitiveArrayFill()
    println("[edge_primitive_array_copy_of]")
    caseEdgePrimitiveArrayCopyOf()
    println("[edge_boxed_int_array_content_equals]")
    caseEdgeBoxedIntArrayContentEquals()
    println("[object_array_equality_throws]")
    caseObjectArrayEqualityThrows()
    println("[edge_primitive_array_to_list_round_trip]")
    caseEdgePrimitiveArrayToListRoundTrip()
    println("[unsigned_array_on_each_indexed]")
    caseUnsignedArrayOnEachIndexed()
    println("[edge_unsigned_primitive_array_as_list_view]")
    caseEdgeUnsignedPrimitiveArrayAsListView()
    println("[edge_unsigned_primitive_array_to_typed_array]")
    caseEdgeUnsignedPrimitiveArrayToTypedArray()
    caseUnsignedArrayReverseRange()
    caseUnsignedArrayGroupByTo()
    println("[unsigned_array_selector_sum]")
    caseUnsignedArraySelectorSum()
    caseUnsignedArrayShuffle()
    println("[unsigned_array_on_each]")
    caseUnsignedArrayInlineContracts()
    caseUnsignedArrayOnEach()
    println("[edge_unsigned_primitive_array_copy_of_new_size_and_init]")
    caseEdgeUnsignedPrimitiveArrayCopyOfNewSizeAndInit()
    println("[edge_unsigned_primitive_array_copy_of_range_returns_unsigned_arrays]")
    caseEdgeUnsignedPrimitiveArrayCopyOfRangeReturnsUnsignedArrays()
    println("[unsigned_array_flat_map_destinations]")
    caseUnsignedArrayFlatMapDestinations()
    println("[unsigned_array_element_at_or_null]")
    caseUnsignedArrayElementAtOrNull()
    println("[edge_list_to_int_array_round_trip]")
    caseEdgeListToIntArrayRoundTrip()
    println("[edge_list_to_byte_array_round_trip]")
    caseEdgeListToByteArrayRoundTrip()
    println("[edge_list_to_long_array_round_trip]")
    caseEdgeListToLongArrayRoundTrip()
    println("[edge_list_to_boolean_array_round_trip]")
    caseEdgeListToBooleanArrayRoundTrip()
    println("[edge_list_to_short_array_round_trip]")
    caseEdgeListToShortArrayRoundTrip()
    println("[edge_list_to_double_array_round_trip]")
    caseEdgeListToDoubleArrayRoundTrip()
    println("[edge_list_to_float_array_round_trip]")
    caseEdgeListToFloatArrayRoundTrip()
    println("[array_readonly_endpoints_accept_widening]")
    caseArrayReadOnlyEndpointsAcceptWidening()
    println("[edge_boxed_int_array_content_hash_code]")
    caseEdgeBoxedIntArrayContentHashCode()
    println("[edge_array_content_and_join_to_string_overloads]")
    caseEdgeArrayContentAndJoinToStringOverloads()
    println("[edge_source_backed_array_content_null_floating_unsigned_edges]")
    caseEdgeSourceBackedArrayContentNullFloatingUnsignedEdges()
    println("[edge_byte_array_element_not_equals_inside_until_range_loop]")
    caseEdgeByteArrayElementNotEqualsInsideUntilRangeLoop()
    println("[edge_range_random_edge_cases]")
    caseEdgeRangeRandomEdgeCases()
    println("[edge_range_random_or_null_and_empty_exceptions]")
    caseEdgeRangeRandomOrNullAndEmptyExceptions()
    println("[signed_range_random_or_null_callbacks_and_bounds]")
    caseSignedRangeRandomOrNullCallbacksAndBounds()

    println("[long_array_sequence_preserves_wide_elements]")
    caseLongArraySequencePreservesWideElements()
    println("[edge_long_range_first_last_or_null]")
    caseEdgeLongRangeFirstLastOrNull()
    println("[edge_progression_constructors_pure_kotlin]")
    caseEdgeProgressionConstructorsPureKotlin()

    println("[ulong_progression_for_each] ${case_codegen_ulong_progression_for_each()}")
    println("[bytearray_initializer_indices]")
    case_codegen_bytearray_initializer_indices()
    println("[byte_array_for_loop_iteration]")
    caseTestByteArrayForLoopIteration()
    println("[int_array_for_loop_iteration]")
    caseTestIntArrayForLoopIteration()
    println("[primitive_array_for_loop_boxes_floating_point_upcasts]")
    caseTestPrimitiveArrayForLoopBoxesFloatingPointUpcasts()
    println("[array_for_loop_snapshots_top_level_backing_field_before_body_updates_it]")
    caseTestArrayForLoopSnapshotsTopLevelBackingFieldBeforeBodyUpdatesIt()
    println("[object_array_for_loop_iteration]")
    caseTestObjectArrayForLoopIteration()
    println("[empty_array_for_loop_does_not_execute_body]")
    caseTestEmptyArrayForLoopDoesNotExecuteBody()
    println("[array_for_loop_continue_and_break]")
    caseTestArrayForLoopContinueAndBreak()
    println("[sized_initializer_primitive_flavor_and_nested_array_for_loop_iteration]")
    caseTestSizedInitializerPrimitiveFlavorAndNestedArrayForLoopIteration()

    println("[array_join_to_string_default]")
    caseArrayJoinToStringDefault()
    println("[unsigned_array_plus_element]")
    unsignedArrayPlusElement()
    println("[array_join_to_string_separator]")
    caseArrayJoinToStringSeparator()
    println("[unsigned_array_map_destination]")
    unsignedArrayMapDestination()
    println("[primitive_array_as_iterable]")
    casePrimitiveArrayAsIterable()
    println("[array_reduce_right_indexed]")
    caseArrayReduceRightIndexed()
    println("[unsigned_array_associate_with]")
    unsignedArrayAssociateWith()
    println("[array_iterable_extensions]")
    caseArrayIterableExtensions()
    println("[unsigned_array_right_folds]")
    unsignedArrayRightFolds()
    println("[array_join_to_string_prefix_postfix]")
    caseArrayJoinToStringPrefixPostfix()
    println("[unsigned_array_plus_array]")
    unsignedArrayPlusArray()
    println("[array_join_to_string_empty]")
    caseArrayJoinToStringEmpty()
    println("[list_array_join_to_string_edge_cases]")
    caseListArrayJoinToStringEdgeCases()
    println("[unsigned_array_last_index_of]")
    unsignedArrayLastIndexOf()
    println("[readonly_vararg_array_joining]")
    readonlyVarargArrayJoining("a", "bc", "def")
    println("[array_random_overloads]")
    caseArrayRandomOverloads()
    println("[primitive_array_user_extensions]")
    casePrimitiveArrayUserExtensions()
    println("[unsigned_array_group_by]")
    unsignedArrayGroupBy()
    println("[covariant_array_view_stores]")
    caseCovariantArrayViewStores()
    caseArrayCopyStringComponents()
    println("[unsigned_array_filter_destination]")
    unsignedArrayFilterDestination()
    println("[int_array_join_to_string]")
    caseIntArrayJoinToString()
    println("[array_any_all_none_capturing_and_empty]")
    caseArrayAnyAllNoneCapturingAndEmpty()
    println("[long_array_to_mutable_list_preserves_min_value_instead_of_null]")
    caseLongArrayToMutableListPreservesMinValueInsteadOfNull()
    println("[ulong_array_to_mutable_list_preserves_max_value_unsigned]")
    caseUlongArrayToMutableListPreservesMaxValueUnsigned()
    println("[uint_array_to_mutable_list_preserves_max_value_unsigned]")
    caseUintArrayToMutableListPreservesMaxValueUnsigned()
    println("[ubyte_array_to_mutable_list_preserves_max_value_unsigned]")
    caseUbyteArrayToMutableListPreservesMaxValueUnsigned()
    println("[ushort_array_to_mutable_list_preserves_max_value_unsigned]")
    caseUshortArrayToMutableListPreservesMaxValueUnsigned()
    println("[generic_array_to_mutable_list_still_works]")
    caseGenericArrayToMutableListStillWorks()
    println("[as_list_views_storage_while_to_mutable_list_copies_it]")
    caseAsListViewsStorageWhileToMutableListCopiesIt()
    println("[fixed_size_object_array_view]")
    caseFixedSizeObjectArrayView()
    println("[array_filtering_live_bulk_view]")
    caseArrayFilteringLiveBulkView()
    println("[shared_array_sorted_by]")
    caseSharedArraySortedBy()
    println("[portable_array_flat_map]")
    casePortableArrayFlatMap()
    println("[unsigned_array_take_count]")
    unsignedArrayTakeCount()
    println("[portable_array_map_indexed]")
    casePortableArrayMapIndexed()
    println("[unsigned_array_take_last_count]")
    unsignedArrayTakeLastCount()
    println("[portable_array_filter_indexed]")
    casePortableArrayFilterIndexed()
    println("[unsigned_array_drop_count]")
    unsignedArrayDropCount()
    println("[portable_array_map_not_null]")
    casePortableArrayMapNotNull()
    println("[unsigned_array_reduce_right]")
    unsignedArrayReduceRight()
    println("[portable_array_filter_not]")
    casePortableArrayFilterNot()
    println("[unsigned_array_reduce_right_indexed]")
    unsignedArrayReduceRightIndexed()
    println("[portable_array_filter_not_null]")
    casePortableArrayFilterNotNull()
    println("[unsigned_array_drop_last_count]")
    unsignedArrayDropLastCount()
    println("[primitive_array_flat_map_range_transform]")
    casePrimitiveArrayFlatMapRangeTransform()
    println("[unsigned_array_slice_range]")
    unsignedArraySliceRange()
    println("[collection_plus_minus_range_receiver]")
    caseCollectionPlusMinusRangeReceiver()
    println("[iterable_minus_live_array]")
    caseIterableMinusLiveArray()
    println("[unsigned_array_slice_indices]")
    unsignedArraySliceIndices()
    println("[array_contains_source]")
    caseArrayContainsSource()
    println("[generic_array_cast_from_any]")
    caseGenericArrayCastFromAny()
    println("[generic_array_cast_component_check]")
    caseGenericArrayCastComponentCheck()
    println("[array_component_functions_and_destructuring]")
    caseArrayComponentFunctionsAndDestructuring()
    println("[codegen_array_reduce_computes_sum]")
    caseCodegenArrayReduceComputesSum()
    println("[codegen_array_reduce_or_null_returns_value_for_non_empty_array]")
    caseCodegenArrayReduceOrNullReturnsValueForNonEmptyArray()
    println("[codegen_array_reduce_indexed_accumulates_with_index]")
    caseCodegenArrayReduceIndexedAccumulatesWithIndex()
    println("[readonly_vararg_array_reductions]")
    readonlyVarargArrayReductions(ReadonlyReductionItem("a"), ReadonlyReductionItem("bc"), ReadonlyReductionItem("def"))
    println("[codegen_array_fold_computes_sum_with_initial]")
    caseCodegenArrayFoldComputesSumWithInitial()
    println("[codegen_array_fold_indexed_accumulates_with_index_and_initial]")
    caseCodegenArrayFoldIndexedAccumulatesWithIndexAndInitial()
    println("[readonly_vararg_array_folds]")
    readonlyVarargArrayFolds("a", "bc", "def")
    println("[codegen_array_as_iterable_and_sum_of_overloads]")
    caseCodegenArrayAsIterableAndSumOfOverloads()
    println("[migrated_primitive_array_bare_and_explicit_size]")
    case_migrated_primitive_array_bare_and_explicit_size()
    println("[readonly_vararg_array_predicates]")
    readonlyVarargArrayPredicates("present", "other", "prefix")
    println("[migrated_array_sum_of_double_selector_representations]")
    case_migrated_array_sum_of_double_selector_representations()
    println("[migrated_list_to_typed_array]")
    case_migrated_list_to_typed_array()
    println("[migrated_any_receiver_array_extension_overload]")
    case_migrated_any_receiver_array_extension_overload()
    println("[array_and_collection_is_empty_conditions]")
    caseArrayAndCollectionIsEmptyConditions()
    println("[byte_array_negative_size]")
    caseByteArrayNegativeSize()
    println("[byte_array_negative_size_generic_catch]")
    caseByteArrayNegativeSizeGenericCatch()
    println("[sibling_array_constructors_negative_size]")
    caseSiblingArrayConstructorsNegativeSize()
    println("[array_of_nulls_negative_size]")
    caseArrayOfNullsNegativeSize()
    println("[string_to_byte_array_no_arg]")
    caseStringToByteArrayNoArg()
    println("[collection_flat_map_range_transform]")
    caseCollectionFlatMapRangeTransform()
    println("[collection_flat_map_range_element_type]")
    caseCollectionFlatMapRangeElementType()
    println("[collection_flat_map_to_range_transform]")
    caseCollectionFlatMapToRangeTransform()
    println("[collection_flat_map_indexed_range_transform]")
    caseCollectionFlatMapIndexedRangeTransform()
    println("[char_range_join_to_string_overloads]")
    caseCharRangeJoinToStringOverloads()
    println("[int_range_and_progression_iterable_members]")
    caseIntRangeAndProgressionIterableMembers()
    println("[collection_slice]")
    caseCollectionSlice()
    println("[explicit_byte_and_short_array_elements]")
    caseExplicitByteAndShortArrayElements()
    println("[primitive_autoboxing_in_array_of]")
    casePrimitiveAutoboxingInArrayOf()
    println("[int_array_sequence_observes_writes]")
    caseIntArraySequenceObservesWrites()
    println("[sequence_array_range_terminals]")
    caseSequenceArrayRangeTerminals()
    println("[unsigned_array_selector_max_of]")
    caseUnsignedArraySelectorMaxOf()
    println("[array_of_element_is_check]")
    caseArrayOfElementIsCheck()
    println("[array_of_indexed_assign_boxing]")
    caseArrayOfIndexedAssignBoxing()
    println("[kuu3993_int_range_foreach_non_local_return]")
    caseKuu3993IntRangeForEachNonLocalReturn()
    println("[range_int_map_indexed]")
    case_range_int_map_indexed()
    println("[range_int_map_not_null]")
    case_range_int_map_not_null()
    println("[range_int_filter_indexed]")
    case_range_int_filter_indexed()
    println("[range_int_find_last]")
    case_range_int_find_last()
    println("[range_int_reduce_indexed]")
    case_range_int_reduce_indexed()
    println("[range_int_reduce]")
    case_range_int_reduce()
    println("[range_int_declining_map_indexed]")
    case_range_int_declining_map_indexed()
    println("[ksp1285_int_range_cross_contains]")
    caseKsp1285IntRangeCrossContains()
    println("[int_range_step_returns_progression]")
    caseIntRangeStepReturnsProgression()
    println("[u_int_range_membership_and_aggregates]")
    caseUIntRangeMembershipAndAggregates()
    caseScopedCrossWidthMembership()
    caseScopedWideRangeAndProgressionOperators()
    caseUIntRangeScopedMembership()
    println("[UnsignedComparisonHighBitSetULong]")
    caseUnsignedComparisonHighBitSetULong()
    println("[UnsignedComparisonULongMaxValueBoundary]")
    caseUnsignedComparisonULongMaxValueBoundary()
    println("[UnsignedComparisonAndToStringUIntUnaffected]")
    caseUnsignedComparisonAndToStringUIntUnaffected()
    println("[unsigned_array_nullable_selector_extrema]")
    caseUnsignedArrayNullableSelectorExtrema()
    println("[ksp1290_uint_range_cross_contains]")
    caseKsp1290UIntRangeCrossContains()
    println("[unsigned_range_membership_operator]")
    caseUnsignedRangeMembershipOperator()
    println("[floating_point_range_membership_and_stringification]")
    caseFloatingPointRangeMembershipAndStringification()
    println("[floating_point_range_endpoint_extensions]")
    println((1.0..3.0).start())
    println((1f..3f).endInclusive())
    println("[inherited_iterator_erasure]")
    caseInheritedIteratorErasure()
    println("[for_in_range_print_sequence]")
    caseForInRangePrintSequence()
    println("[range_long_min_erased_iteration]")
    case_range_long_min_erased_iteration()
    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[kuu_3600_extension_prefix_inc_default_arg]")
    caseExtensionPrefixIncDefaultArgument()
    println("[kuu_2917_unsigned_prefix_increment_decrement_boxing]")
    caseUnsignedPrefixIncrementDecrementBoxing()
    println("[kuu_3790_ulong_narrow_literal_incdec_boxing]")
    caseULongNarrowLiteralIncDecBoxing()
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
    println("[array_first_not_null_of] ${caseArrayFirstNotNullOf()}")
    println("[migrated_array_first_and_last_zero_arg_return_endpoints_and_throw_when_empty]")
    caseMigratedArrayFirstAndLastZeroArgReturnEndpointsAndThrowWhenEmpty()
    println("[migrated_array_first_and_last_with_predicate_return_match_or_throw]")
    caseMigratedArrayFirstAndLastWithPredicateReturnMatchOrThrow()
    println("[unsigned_array_zip_iterable]")
    caseUnsignedZipIterable()
    println("[deep_string_checked_element]")
    caseDeepStringCheckedElement()
    println("[edge_random_next_long_range]")
    caseEdgeRandomNextLongRange()
    println("[unsigned_array_plus_collection]")
    caseUnsignedPlusCollection()
    println("[edge_random_next_int_range]")
    caseEdgeRandomNextIntRange()

    println("[unsigned_array_selector_min_of]")
    caseUnsignedArraySelectorMinOf()
    println("[unsigned_array_comparator_extrema]")
    caseUnsignedArrayComparatorExtrema()
    caseSeededAndEmptyRanges()
    println("[unsigned_array_zip_arrays]")
    caseUnsignedZipArrays()
    println("[seeded_range_random_and_random_or_null]")
    caseSeededRangeRandomAndRandomOrNull()
    println("[deep_hash_checked_element]")
    caseDeepHashCheckedElement()
    println("[unsigned_random_range_source_contracts]")
    caseUnsignedRandomRangeSourceContracts()
    caseVirtualDispatch()
    println("[unsigned_array_by_throwing]")
    caseUnsignedArrayByThrowing()
    println("[unsigned_array_by_or_null]")
    caseUnsignedArrayByOrNull()
    caseIntRangeOrdinaryInlineFold()
    caseDefaultRangeMaxima()
    println("[signed_explicit_range_random]")
    caseSignedExplicitRangeRandom()
    println("[deep_equals_checked_element]")
    caseDeepEqualsCheckedElement()
}

private class DeepStringThrowingElement {
    var calls = 0
    override fun toString(): String { calls++; throw IllegalStateException("deep string callback") }
}

private class DeepStringCountingElement {
    var calls = 0
    override fun toString(): String { calls++; return "element" }
}

private fun caseDeepStringCheckedElement() {
    val throwing = DeepStringThrowingElement()
    val counting = DeepStringCountingElement()
    try {
        println(arrayOf(arrayOf<Any?>(throwing, counting)).contentDeepToString())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(throwing.calls)
    println(counting.calls)
    println(arrayOf(arrayOf<Any?>(counting, counting)).contentDeepToString())
    println(counting.calls)
    println(arrayOf(arrayOf<Any?>(null, counting)).contentDeepToString())
    println(counting.calls)
    val self = arrayOfNulls<Any?>(1)
    self[0] = self
    println(self.contentDeepToString())
}

private fun primitiveArrayReduceNonLocalReturn(): String {
    intArrayOf(2, 4, 8).reduceIndexed { index, accumulator, element ->
        if (element == 4) return "$index:$accumulator"
        element
    }
    return "miss"
}

private class DeepHashThrowingElement {
    override fun hashCode(): Int { throw IllegalStateException("deep hash callback") }
}

private class DeepHashCountingElement {
    var calls = 0
    override fun hashCode(): Int { calls++; return 7 }
}

private fun caseDeepHashCheckedElement() {
    val counting = DeepHashCountingElement()
    try {
        println(arrayOf(arrayOf<Any?>(DeepHashThrowingElement(), counting)).contentDeepHashCode())
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(counting.calls)
    println(arrayOf(arrayOf<Any?>(counting, counting)).contentDeepHashCode())
    println(counting.calls)
    println(arrayOf(arrayOf<Any?>(null, counting)).contentDeepHashCode())
    println(counting.calls)
}
