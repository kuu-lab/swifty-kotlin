import kotlin.random.Random

// KUU-3600: a prefix increment with an omitted extension-operator argument
// must call the default-argument stub even when no postfix increment precedes it.
class A
operator fun A.inc(s: String = "OK"): A = this

var defaultCalls = 0
fun defaultStep(): Int {
    defaultCalls += 1
    return 2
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

private fun caseIntRangeStepReturnsProgression() {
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

private fun caseForInRangePrintSequence() {
    for (i in 1..4) {
        print(i)
    }
    println()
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

private fun caseIntArrayJoinToString() {
    println(arrayOf(7, 8, 9).joinToString("-"))
}

private fun caseArrayJoinToStringDefault() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString())
    println(arr.joinToString { (it * 10).toString() })
}

private fun caseArrayJoinToStringSeparator() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString(" | "))
    println(arr.joinToString(",") { (it * 10).toString() })
}

private fun caseArrayJoinToStringPrefixPostfix() {
    val arr = arrayOf(1, 2, 3)
    println(arr.joinToString(separator = ":", prefix = "[", postfix = "]"))
}

private fun caseArrayJoinToStringEmpty() {
    val empty = emptyArray<Int>()
    println(empty.joinToString())
    println(empty.joinToString(prefix = "<", postfix = ">"))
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

private fun casePrimitiveArrayFlatMapRangeTransform() {
    println(intArrayOf(1, 2, 3).flatMap { 1..it })
    println(arrayOf(1, 2, 3).flatMap { 1..it })
}

private fun caseCollectionPlusMinusRangeReceiver() {
    println((1..5).minus(3))
    println((1..5).plus(6))
    println((1..5).minus(listOf(1, 2)))
}

private fun caseArrayContainsSource() {
    val arr = arrayOf(1, 2, 3)
    println(arr.contains(2))
    println(arr.contains(4))
    println(arr.indexOf(2))
    println(arr.lastIndexOf(2))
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

private fun caseCollectionSlice() {
    printSlices(listOf(10, 20, 30, 40, 50))
    println(listOf("a", "b", "c").slice(0..1))
    println(listOf("a", "b", "c").slice(listOf(2, 0)))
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
}

fun main() {
    println("[collection_member_rewrite_ranges]")
    caseCollectionMemberRewriteRanges()
    println("[array_is_array_of_matches_component_assignability]")
    caseArrayIsArrayOfMatchesComponentAssignability()
    println("[list_sum_of_with_unsigned_selector_executes_through_bundled_kotlin]")
    caseListSumOfWithUnsignedSelectorExecutesThroughBundledKotlin()
    println("[list_sum_on_non_int_element_types_executes_through_bundled_kotlin]")
    caseListSumOnNonIntElementTypesExecutesThroughBundledKotlin()
    println("[unsigned_array_copy_conversions]")
    caseUnsignedArrayCopyConversions()
    println("[println_char_array_prints_contents]")
    casePrintlnCharArrayPrintsContents()
    println("[char_array_constructors_execute_with_expected_contents]")
    caseCharArrayConstructorsExecuteWithExpectedContents()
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
    println("[array_join_to_string_separator]")
    caseArrayJoinToStringSeparator()
    println("[array_join_to_string_prefix_postfix]")
    caseArrayJoinToStringPrefixPostfix()
    println("[array_join_to_string_empty]")
    caseArrayJoinToStringEmpty()
    println("[list_array_join_to_string_edge_cases]")
    caseListArrayJoinToStringEdgeCases()
    println("[array_random_overloads]")
    caseArrayRandomOverloads()
    println("[primitive_array_user_extensions]")
    casePrimitiveArrayUserExtensions()
    println("[covariant_array_view_stores]")
    caseCovariantArrayViewStores()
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
    println("[primitive_array_flat_map_range_transform]")
    casePrimitiveArrayFlatMapRangeTransform()
    println("[collection_plus_minus_range_receiver]")
    caseCollectionPlusMinusRangeReceiver()
    println("[array_contains_source]")
    caseArrayContainsSource()
    println("[generic_array_cast_from_any]")
    caseGenericArrayCastFromAny()
    println("[generic_array_cast_component_check]")
    caseGenericArrayCastComponentCheck()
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
    println("[collection_slice]")
    caseCollectionSlice()
    println("[explicit_byte_and_short_array_elements]")
    caseExplicitByteAndShortArrayElements()
    println("[primitive_autoboxing_in_array_of]")
    casePrimitiveAutoboxingInArrayOf()
    println("[sequence_array_range_terminals]")
    caseSequenceArrayRangeTerminals()
    println("[array_of_element_is_check]")
    caseArrayOfElementIsCheck()
    println("[array_of_indexed_assign_boxing]")
    caseArrayOfIndexedAssignBoxing()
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
    println("[int_range_step_returns_progression]")
    caseIntRangeStepReturnsProgression()
    println("[u_int_range_membership_and_aggregates]")
    caseUIntRangeMembershipAndAggregates()
    println("[unsigned_range_membership_operator]")
    caseUnsignedRangeMembershipOperator()
    println("[floating_point_range_membership_and_stringification]")
    caseFloatingPointRangeMembershipAndStringification()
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
}
