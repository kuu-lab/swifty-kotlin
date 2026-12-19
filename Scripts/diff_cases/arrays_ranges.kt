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
    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
}
