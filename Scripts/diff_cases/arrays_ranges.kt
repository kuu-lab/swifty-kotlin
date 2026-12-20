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

fun caseArrayMutationAndRange(): String {
    val values = IntArray(5) { it + 1 }
    for (index in 1..3) {
        values[index] *= index
    }
    return values[3].toString()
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

fun main() {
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
