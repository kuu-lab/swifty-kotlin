fun caseArrayMutationAndRange(): String {
    val values = IntArray(5) { it + 1 }
    for (index in 1..3) {
        values[index] *= index
    }
    return values[3].toString()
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

private fun case_codegen_bytearray_initializer_indices() {
    val a = ByteArray(3) { it.toByte() }
    println(a.joinToString())
}

fun main() {
    println("[ulong_progression_for_each] ${case_codegen_ulong_progression_for_each()}")
    println("[bytearray_initializer_indices]")
    case_codegen_bytearray_initializer_indices()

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
    println("[array_any_all_none_capturing_and_empty]")
    caseArrayAnyAllNoneCapturingAndEmpty()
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
    println("[array_of_element_is_check]")
    caseArrayOfElementIsCheck()
    println("[array_of_indexed_assign_boxing]")
    caseArrayOfIndexedAssignBoxing()
    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
}
