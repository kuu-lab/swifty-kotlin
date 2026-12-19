import kotlin.random.Random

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

@OptIn(ExperimentalStdlibApi::class)
private fun caseEdgeArrayCopyContractBoundariesAndOverlap() {
    val values = arrayOf(1, 2, 3)
    println(values.copyOf(2).toList())
    println(values.copyOf(5).toList())
    println(values.copyOf(5) { index -> index * 10 }.toList())
    println(values.copyOfRange(1, 3).toList())

    val overlap = intArrayOf(1, 2, 3, 4)
    overlap.copyInto(overlap, destinationOffset = 1, startIndex = 0, endIndex = 3)
    println(overlap.toList())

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

private fun caseEdgeLongRangeFirstLastOrNull() {
    println((1L..5L).firstOrNull())
    println((1L..5L).lastOrNull())
    println((10L..1L).firstOrNull())
    println((10L..1L).lastOrNull())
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

fun main() {
    println("[edge_primitive_array_zero_init]")
    caseEdgePrimitiveArrayZeroInit()
    println("[edge_primitive_array_size_zero]")
    caseEdgePrimitiveArraySizeZero()
    println("[edge_primitive_array_factory_vs_zero_init]")
    caseEdgePrimitiveArrayFactoryVsZeroInit()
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
    println("[edge_array_in_place_sorting_and_destructuring]")
    caseEdgeArrayInPlaceSortingAndDestructuring()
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
    println("[edge_data_class_array_property_to_string]")
    caseEdgeDataClassArrayPropertyToString()
    println("[edge_array_copy_contract_boundaries_and_overlap]")
    caseEdgeArrayCopyContractBoundariesAndOverlap()
    println("[edge_array_sorted_array_with]")
    caseEdgeArraySortedArrayWith()
    println("[edge_array_of_nulls]")
    caseEdgeArrayOfNulls()
    println("[edge_array_first_not_null_of_or_null]")
    caseEdgeArrayFirstNotNullOfOrNull()
    println("[edge_array_of_boxes_primitives]")
    caseEdgeArrayOfBoxesPrimitives()
    println("[edge_array_map_filter]")
    caseEdgeArrayMapFilter()
    println("[edge_array_for_each]")
    caseEdgeArrayForEach()
    println("[edge_array_fold_reduce]")
    caseEdgeArrayFoldReduce()
    println("[edge_array_find]")
    caseEdgeArrayFind()
    println("[edge_array_any_all_none]")
    caseEdgeArrayAnyAllNone()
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
    println("[edge_unsigned_collection_to_primitive_array_conversions]")
    caseEdgeUnsignedCollectionToPrimitiveArrayConversions()
    println("[edge_primitive_array_fill]")
    caseEdgePrimitiveArrayFill()
    println("[edge_primitive_array_copy_of]")
    caseEdgePrimitiveArrayCopyOf()
    println("[edge_boxed_int_array_content_equals]")
    caseEdgeBoxedIntArrayContentEquals()
    println("[edge_primitive_array_to_list_round_trip]")
    caseEdgePrimitiveArrayToListRoundTrip()
    println("[edge_unsigned_primitive_array_as_list_view]")
    caseEdgeUnsignedPrimitiveArrayAsListView()
    println("[edge_unsigned_primitive_array_to_typed_array]")
    caseEdgeUnsignedPrimitiveArrayToTypedArray()
    println("[edge_unsigned_primitive_array_copy_of_new_size_and_init]")
    caseEdgeUnsignedPrimitiveArrayCopyOfNewSizeAndInit()
    println("[edge_unsigned_primitive_array_copy_of_range_returns_unsigned_arrays]")
    caseEdgeUnsignedPrimitiveArrayCopyOfRangeReturnsUnsignedArrays()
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

    println("[edge_long_range_first_last_or_null]")
    caseEdgeLongRangeFirstLastOrNull()
    println("[edge_progression_constructors_pure_kotlin]")
    caseEdgeProgressionConstructorsPureKotlin()

    println("[ulong_progression_for_each] ${case_codegen_ulong_progression_for_each()}")
    println("[bytearray_initializer_indices]")
    case_codegen_bytearray_initializer_indices()

    println("[array_mutation_range] ${caseArrayMutationAndRange()}")
    println("[unsigned_progression_generic_read] ${caseUnsignedProgressionAndGenericRead()}")
}
