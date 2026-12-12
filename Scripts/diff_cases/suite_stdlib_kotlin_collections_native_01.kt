private fun case_stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n() {
    val deque = ArrayDeque<Int>()
    println(deque.isEmpty())
    println(deque.add(1))
    deque.add(1, 2)
    deque.add(0, 0)
    deque.add(deque.size, 3)
    println(deque)

    println(deque.addAll(listOf(7, 8)))
    println(deque.addAll(2, listOf(4, 5)))
    println(deque)
    println(deque.contains(5))
    println(deque.contains(9))
    println(5 in deque)
    println(9 !in deque)
    println(deque.indexOf(7))
    deque.addLast(7)
    println(deque.lastIndexOf(7))

    println(deque.remove(4))
    println(deque.remove(9))
    println(deque.removeAt(0))
    println(deque.removeAt(deque.size - 1))
    println(deque.set(1, 40))
    println(deque.set(1, 41))
    deque[1] = 42
    println(deque[1])
    println(deque)
    println(deque.removeAll(listOf(40, 7)))
    println(deque)
    println(deque.retainAll(listOf(2, 3, 8)))
    println(deque)

    val array = deque.toArray()
    println(array.size)
    println(array[0])
    println(array[array.size - 1])

    val destination = arrayOfNulls<Int?>(5)
    destination[0] = 99
    destination[1] = 98
    destination[2] = 97
    destination[3] = 96
    destination[4] = 95
    val returned = deque.toArray(destination)
    println(returned === destination)
    println(destination[0])
    println(destination[deque.size])

    val smallDestination = arrayOfNulls<Int?>(1)
    val smallResult = deque.toArray(smallDestination)
    println(smallResult === smallDestination)
    println(smallResult.size)
    println(smallResult[0])

    try {
        deque.add(-1, 0)
    } catch (e: IndexOutOfBoundsException) {
        println(e.message)
    }
    try {
        deque.removeAt(deque.size)
    } catch (e: IndexOutOfBoundsException) {
        println(e.message)
    }

    val wrapped = ArrayDeque<Int>()
    var wrappedIndex = 0
    while (wrappedIndex < 8) {
        wrapped.addLast(wrappedIndex)
        wrappedIndex += 1
    }
    wrappedIndex = 0
    while (wrappedIndex < 3) {
        wrapped.removeFirst()
        wrappedIndex += 1
    }
    wrappedIndex = 8
    while (wrappedIndex < 11) {
        wrapped.addLast(wrappedIndex)
        wrappedIndex += 1
    }
    wrapped.add(2, 99)
    println(wrapped)
    println(wrapped.removeAt(4))
    println(wrapped)

    val nullable = ArrayDeque<String?>()
    nullable.add(null)
    nullable.addLast("value")
    println(nullable.contains(null))
    println(nullable.indexOf(null))
    println(nullable.toArray()[0])

    deque.clear()
    println(deque.isEmpty())
    println(deque.removeFirstOrNull())
    println(deque.removeLastOrNull())
}

private fun case_stdlib_kotlin_collections_ArrayDeque_n_n() {
    val copied = ArrayDeque(listOf(1, 2, 3))
    println(copied.size)
    println(copied.first())
    println(copied.last())

    val sized = ArrayDeque<Int>(4)
    sized.addLast(9)
    println(sized.size)
    println(sized.first())

    try {
        ArrayDeque<Int>(-1)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun case_stdlib_kotlin_collections_ArrayList_ArrayList_n() {
    val list = ArrayList<String?>()
    println(list.isEmpty())
    println(list.size)

    // Capacity hints are contract-only no-ops; the list stays usable.
    list.ensureCapacity(16)
    list.trimToSize()
    println(list.size)

    println(list.add("a"))
    list.add(0, "b")
    println(list.addAll(listOf("c", "d")))
    println(list.addAll(1, listOf("x")))
    println(list.size)
    println(list.toString())
    println(list)

    println(list.get(0))
    println(list[2])
    println(list.indexOf("d"))
    println(list.lastIndexOf("b"))
    println(list.indexOf("missing"))
    println(list.contains("x"))
    println(list.containsAll(listOf("b", "d")))

    println(list.set(0, "B"))
    println(list.removeAt(1))
    println(list.size)

    println(list.remove("d"))
    println(list.remove("missing"))
    println(list.removeAll(listOf("c")))
    list.add("z")
    println(list.retainAll(listOf("B", "a")))
    println(list.toString())

    // Structural equality/hashCode agree across list implementations.
    val same = ArrayList(list)
    println(list.equals(same))
    println(list == same)
    println(list.hashCode() == same.hashCode())
    val asMutable: MutableList<String?> = same
    println(list == asMutable)
    println(list.equals(hashSetOf("B", "a")))
    println(list.equals("not a list"))
    println(same.equals(same))

    val iter = list.iterator()
    println(iter.hasNext())
    println(iter.next())
    val listIter = list.listIterator()
    println(listIter.next())
    println(listIter.nextIndex())
    println(listIter.hasPrevious())
    println(listIter.previousIndex())
    println(listIter.previous())
    println(list.listIterator(1).next())

    val sub = list.subList(0, 1)
    println(sub.size)
    println(sub.get(0))

    list.clear()
    println(list.isEmpty())
    println(list.size)
}

private fun case_stdlib_kotlin_collections_HashMap_HashMap_n() {
    val map = HashMap<String, Int?>()
    println(map.isEmpty())
    println(map.size)
    println(map.put("a", 1))
    println(map.put("b", null))
    println(map.size)
    println(map.containsKey("b"))
    println(map.containsValue(null))
    println(map.containsValue(1))
    println(map["a"])
    println(map.remove("a"))
    println(map.remove("missing"))
    map.put("n", 1)
    println(map.keys.toList().joinToString(","))
    println(map.values.toList().joinToString(","))
    println(map.entries.toList().joinToString(";") { "${it.key}=${it.value}" })

    val copy = HashMap(map)
    println(map == copy)
    println(copy == map)
    println(map.hashCode() == copy.hashCode())
    println(map is Map<*, *>)
    println(map is MutableMap<*, *>)
    println(map.toString())

    val additional = HashMap<String, Int?>()
    additional.put("c", 3)
    map.putAll(additional)
    println(map.size)
    map.clear()
    println(map.isEmpty())
}

private fun case_stdlib_kotlin_collections_HashSet_HashSet_n() {
    val set = HashSet<String?>()
    println(set.isEmpty())
    println(set.size)
    println(set.add("a"))
    println(set.add("b"))
    println(set.add("a"))
    println(set.size)
    println(set.contains("a"))
    println(set.contains("c"))
    println(set.add(null))
    println(set.contains(null))

    val copy = HashSet(set)
    println(copy.size)
    println(copy == set)

    println(set.remove("b"))
    println(set.remove("missing"))
    println(set.size)

    val extra = HashSet<String?>()
    extra.add("x")
    extra.add("a")
    println(set.addAll(extra))
    println(set.addAll(extra))
    println(set.size)

    println(set.removeAll(listOf("x", "nope")))
    println(set.size)
    println(set.retainAll(listOf("a", null)))
    println(set.size)

    // HashSet iteration order is implementation-defined; sort for a stable oracle.
    val sorted = set.toList().sortedBy { it ?: "" }
    println(sorted.joinToString(","))

    val iter = set.iterator()
    var iterated = 0
    while (iter.hasNext()) {
        iter.next()
        iterated += 1
    }
    println(iterated)

    val viaInterface: MutableSet<String?> = set
    println(viaInterface.isEmpty())

    set.clear()
    println(set.isEmpty())
    println(set.size)
    println(set.isEmpty() && set.size == 0)
}

private fun case_stdlib_kotlin_collections_HashSet_n_n() {
    val empty = HashSet<String>()
    println(empty.isEmpty())
    val sized = HashSet<String>(4)
    println(sized.add("one"))
    println(sized.contains("one"))
    val copied = HashSet(listOf("a", "b", "a"))
    println(copied.size)
    val tuned = HashSet<Int>(2, 0.5f)
    println(tuned.add(5))
    println(tuned.contains(5))
    try {
        HashSet<Int>(-1)
        println("unexpected capacity")
    } catch (e: IllegalArgumentException) {
        println("capacity rejected")
    }
    try {
        HashSet<Int>(2, 0.0f)
        println("unexpected load factor")
    } catch (e: IllegalArgumentException) {
        println("load factor rejected")
    }
}

private fun case_stdlib_kotlin_collections_IndexedValue_IndexedValue_n() {
    val entry: IndexedValue<String> = IndexedValue(7, "x")
    println(entry.index)
    println(entry.value)
    println(entry.component1())
    println(entry.component2())
    println(entry.copy())
    println(entry.copy(index = 8))
    println(entry.copy(value = "y"))
    println(entry == IndexedValue(7, "x"))
    println(entry.hashCode() == IndexedValue(7, "x").hashCode())
    println(entry.toString())
}

private fun case_stdlib_kotlin_collections_Iterable_minus() {
    val values: Iterable<Int> = listOf(1, 2, 2, 3, 4)
    println(values.minus(sequenceOf(2, 4)))
    println(values.minus(arrayOf(2, 4)))
    println(values.minus(2))
    println(values.minus(listOf(2, 4)))
    println(values)

    val nullable: Iterable<String?> = listOf("x", null, "x", "y")
    val nullableArray: Array<out String?> = arrayOf(null)
    val nullableSequence: Sequence<String?> = sequenceOf("x", null)
    println(nullable.minus(nullableArray))
    println(nullable.minus(nullableSequence))

    val emptyArrayOf: Array<Int> = emptyArray()
    println(emptyArray<Int>().let { values.minus(it) })
    println(values.minus(emptySequence<Int>()))
    println(values.minus(emptyArrayOf))

    fun arrayIsEmptyBranch(elements: Array<out Int>): Int {
        return if (elements.isEmpty()) 1 else 2
    }
    println(arrayIsEmptyBranch(arrayOf(1)))
    println(arrayIsEmptyBranch(emptyArray<Int>()))
}

// KSP-1001: List-specific overloads must preserve the Kotlin stdlib return
// type while keeping the generic Iterable overload available.
private fun case_stdlib_kotlin_collections_List_n() {
    val values: List<String?> = listOf("a", "b")
    val checked: List<String> = values.requireNoNulls()
    println(checked)

    val iterable: Iterable<String?> = listOf("x", "y")
    val iterableChecked: Iterable<String> = iterable.requireNoNulls()
    println(iterableChecked)

    val indexed = listOf(0, 1, 2, 3)
    println(indexed.slice(1..2))
    println(indexed.slice(listOf(3, 1, 3)))

    try {
        listOf<String?>("a", null).requireNoNulls()
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("null")
    }
}

private fun case_stdlib_kotlin_collections_Map_any() {
    val empty = emptyMap<String?, Int?>()
    val nonEmpty = mapOf<String?, Int?>(null to null, "value" to 1)

    println(empty.any())
    println(nonEmpty.any())
    println(nonEmpty.any { entry -> entry.key == null && entry.value == null })
    println(nonEmpty.any { false })
}

private fun case_stdlib_kotlin_collections_Map_count() {
    val empty: Map<String?, Int?> = emptyMap()
    val values: Map<String?, Int?> = mapOf(null to null, "a" to 1, "b" to null)
    println(empty.count())
    println(values.count())
    println(values.count { it.key == null })
    println(values.count { it.value == null })
}

private fun case_stdlib_kotlin_collections_Map_filter() {
    val source = mapOf("a" to 1, "b" to 2, "c" to 3)

    val filterDestination = mutableMapOf<Any?, Any?>("a" to 99, "seed" to 0)
    val filterResult: MutableMap<Any?, Any?> = source.filterTo(filterDestination) { it.value >= 2 }
    println("filterTo identity=${filterResult === filterDestination} value=$filterDestination")

    val filterNotDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val filterNotResult: MutableMap<Any?, Any?> = source.filterNotTo(filterNotDestination) { it.value >= 2 }
    println("filterNotTo identity=${filterNotResult === filterNotDestination} value=$filterNotDestination")

    val emptyDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val emptyResult = emptyMap<String, Int>().filterTo(emptyDestination) { true }
    println("empty identity=${emptyResult === emptyDestination} value=$emptyDestination")

    val nullableSource = mapOf<String?, Int?>(null to null, "value" to 2)
    val nullableDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val nullableResult: MutableMap<Any?, Any?> = nullableSource.filterNotTo(nullableDestination) { it.value == null }
    println("nullable identity=${nullableResult === nullableDestination} value=$nullableDestination")

    val interrupted = mutableMapOf<Any?, Any?>("seed" to 0)
    try {
        source.filterTo(interrupted) {
            if (it.key == "b") throw IllegalStateException("stop")
            true
        }
    } catch (exception: IllegalStateException) {
        println("exception=${exception.message} partial=$interrupted")
    }
}

private fun case_stdlib_kotlin_collections_Map_get() {
    val map: Map<String, Int?> = mapOf("present" to null, "number" to 7)
    println(map["present"])
    println(map["missing"])
    println(map.getOrElse("present") { 11 })
    println(map.getOrElse("missing") { 13 })
    println(map.getValue("present"))

    var defaultCalls = 0
    val withNullDefault = map.withDefault {
        defaultCalls += 1
        null
    }
    println(withNullDefault.getValue("missing"))
    println(defaultCalls)

    try {
        map.getValue("missing")
    } catch (error: NoSuchElementException) {
        println(error.message)
    }

    val delegateMap: Map<String, Int> = mapOf("delegatedValue" to 42)
    val delegatedValue: Int by delegateMap
    println(delegatedValue)
}

private fun case_stdlib_kotlin_collections_Map_none() {
    val empty = emptyMap<String?, Int?>()
    val nonEmpty = mapOf<String?, Int?>(null to null, "value" to 1)
    val projected: Map<Any?, Number> = mapOf<Any?, Number>(null to 1, "value" to 2.0)

    println(empty.none())
    println(nonEmpty.none())
    println(projected.none())
    println(nonEmpty.none { entry -> entry.key == null && entry.value == null })
    println(nonEmpty.none { false })
    println(nonEmpty.isEmpty())
    println(emptyList<Int>().none())
    println(emptySet<Int>().none())
    println(emptySequence<Int>().none())
}

// KSP-1070: MutableIterable.iterator is source-backed and must preserve the
// mutable iterator contract for the runtime-backed LinkedHashSet implementation.

private fun case_stdlib_kotlin_collections_MutableIterable_MutableIterable_n() {
    val set: LinkedHashSet<Int> = linkedSetOf(1, 2, 3)
    val iterable: MutableIterable<Int> = set
    val iterator: MutableIterator<Int> = iterable.iterator()

    println(iterator.next())
    iterator.remove()
    println(set)
}

private fun case_stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n() {
    val map: MutableMap<String, Int> = mutableMapOf("key" to 1)
    val entry = map.iterator().next()
    println(entry.setValue(42))
    println(entry.value)
    println(map["key"])
}

private fun case_stdlib_kotlin_collections_MutableMap_n() {
    val map: MutableMap<String, Int?> = mutableMapOf("a" to 1, "nullable" to null)

    println(map.getOrPut("nullable") { 2 })
    println(map.getOrPut("missing") { null })

    map -= "a"
    map -= listOf("missing")
    map -= sequenceOf("none")
    map -= arrayOf("none2")

    map += ("x" to 10)
    map += listOf("x" to 11, "y" to 12)
    map += sequenceOf("y" to 13, "z" to 14)
    map += arrayOf("z" to 15, "w" to 16)
    map += mapOf("w" to 17, "v" to 18)

    map.putAll(listOf("v" to 19, "u" to 20))
    map.putAll(sequenceOf("u" to 21, "t" to 22))
    map.putAll(arrayOf("t" to 23, "s" to 24))

    map["set"] = 25
    println(map.remove("nullable"))
    println(map.remove("absent"))

    val delegatedMap: MutableMap<String, Int> = mutableMapOf()
    var delegated: Int by delegatedMap
    delegated = 31
    println(delegated)

    val defaulted = map.withDefault { key -> if (key == "null") null else key.length }
    println(defaulted.getValue("null"))
    defaulted["wrapper"] = 26
    println(map["wrapper"])

    val iterator = map.iterator()
    if (iterator.hasNext()) {
        val entry = iterator.next()
        println(entry.key)
        entry.setValue(999)
        iterator.remove()
    }
    println(map)
}

private fun case_stdlib_kotlin_collections_Sequence_n() {
    val source = sequenceOf("first" to 1, "second" to 2, "first" to 3)
    val fresh: Map<String, Int> = source.toMap()
    println(fresh)

    val destination = mutableMapOf("existing" to 0, "first" to -1)
    val returned: MutableMap<String, Int> = source.toMap(destination)
    println(returned === destination)
    println(destination)

    val nullable: Map<String?, Int?> = sequenceOf(
        Pair<String?, Int?>(null, null),
        Pair<String?, Int?>("x", 1),
        Pair<String?, Int?>(null, 2)
    ).toMap()
    println(nullable)

    val emptyDestination = mutableMapOf("keep" to 7)
    emptySequence<Pair<String, Int>>().toMap(emptyDestination)
    println(emptyDestination)
}

private fun case_stdlib_kotlin_collections_Set_n() {
    val values: Set<Int?> = setOf(1, null, 2, 3)
    val iterable: Iterable<Int?> = listOf(2, null, 9, 9)
    val sequence: Sequence<Int?> = sequenceOf(3, 9, 3)
    val array: Array<Int?> = arrayOf(1, null, 8, 8)

    println(values)
    println(values - 2)
    println(values - iterable)
    println(values - sequence)
    println(values - array)
    println(values.minusElement(null))
    println((null as Set<Int?>?).orEmpty())
    println(values + 4)
    println(values + iterable)
    println(values + sequence)
    println(values + array)
    println(values.plusElement(8))
    println(values)
}

private fun case_stdlib_kotlin_collections_n_ArrayList() {
    val input: Collection<Int> = listOf(1, 2, 3)
    val empty = ArrayList<Int>()
    val capacity = ArrayList<Int>(4)
    val copied = ArrayList(input)
    val fromFactory = arrayListOf(4, 5)

    empty.add(0)
    val mutable: MutableList<Int> = empty
    mutable.add(6)

    println(empty.size)
    println(capacity.size)
    println(copied.size)
    println(fromFactory.size)
    println(empty is ArrayList<*>)
    println(empty is MutableList<*>)
    println(empty is RandomAccess)

    // BUG-247 regression: clear() on an empty ArrayList used to crash
    // (kk_array_get_inbounds), because the inherited AbstractMutableList
    // default routed through listIterator(), which reads the modCount field.
    val toClear = ArrayList<Int>()
    val emptyIterator = toClear.listIterator()
    println(emptyIterator.hasNext())
    val emptySubList = toClear.subList(0, 0)
    println(emptySubList.size)
    toClear.clear()
    println(toClear.isEmpty())
    toClear.add(1)
    toClear.add(2)
    toClear.clear()
    println(toClear.isEmpty())
}

private fun case_stdlib_kotlin_collections_n_HashMap() {
    val map = HashMap<String, Int>()
    map["a"] = 1
    map["b"] = 2
    val typed: HashMap<String, Int> = HashMap<String, Int>()
    typed["typed"] = 4

    val mutable: MutableMap<String, Int> = map
    mutable["c"] = 3
    println(map["a"])
    println(map.remove("b"))
    println(map["missing"])
    println(map.size)
    println(map.entries.toList().joinToString(",") { "${it.key}=${it.value}" })

    val copy = HashMap(map)
    println(copy == map)
    println(map == copy)
    println(map is HashMap<*, *>)
    println(map is MutableMap<*, *>)

    val withCapacity = HashMap<String, Int>(8)
    val withLoadFactor = HashMap<String, Int>(8, 0.75f)
    withCapacity["capacity"] = 8
    withLoadFactor["load"] = 75
    println(withCapacity.size + withLoadFactor.size + typed.size)
}

// KSP-936: source-backed kotlin.collections.HashSet keeps its nominal class
// identity while reusing the shared mutable-set storage and operation bridges.

private fun case_stdlib_kotlin_collections_n_HashSet() {
    val source: HashSet<Int> = HashSet<Int>()
    source.add(1)
    source.add(1)
    source.add(2)

    val sized = HashSet<Int>(8)
    sized.add(6)
    println(sized.size)

    val copied = HashSet(source)
    source.add(3)
    copied.add(4)

    println(source.size)
    println(copied.size)
    println(copied is HashSet<*>)
    println(copied is MutableSet<*>)

    val mutable: MutableSet<Int> = copied
    mutable.add(5)
    println(copied.size)
    println(copied.contains(3))
    println(source.contains(4))

    val expected = HashSet(listOf(1, 2, 4, 5))
    println(copied == expected)
    println(copied.hashCode() == expected.hashCode())

    var iterated = ""
    for (value in copied) {
        iterated += "$value,"
    }
    println(iterated)
}

private fun case_stdlib_kotlin_collections_n_List_interface() {
    var calls = 0
    val values = List(4) { index ->
        calls += 1
        index * 3
    }

    println(values.size)
    println(calls)
    println(values[1])
    println(values.getOrNull(8))
    println(values.getOrElse(8) { -1 })
    println(values.elementAt(2))

    try {
        List(-1) { 0 }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

// KSP-944: source-backed MutableList shell and initializer factory.
private fun case_stdlib_kotlin_collections_n_MutableList() {
    var calls = 0
    val values = MutableList(4) { index ->
        calls++
        index * 2
    }

    println(values)
    println("calls=$calls")

    values[1] = 99
    values.add(2, 7)
    val removed = values.removeAt(0)
    val throughInterface: MutableList<Int> = values
    println("removed=$removed values=$throughInterface")
    println("indexed=${throughInterface[1]} size=${throughInterface.size}")

    try {
        MutableList(-1) {
            calls += 100
            it
        }
        println("negative-not-thrown")
    } catch (e: IllegalArgumentException) {
        println("negative=${e.message}")
    }
    println("calls=$calls")

    val empty = MutableList(0) {
        calls += 1000
        it
    }
    println("empty=$empty calls=$calls")
}

// KSP-946: source-backed MutableMap with residual mutation and view dispatch.
private fun case_stdlib_kotlin_collections_n_MutableMap() {
    val map: MutableMap<String, Int?> = mutableMapOf("present" to 1, "nullable" to null)
    map["present"] = 2
    println(map.put("present", null) ?: -1)
    println(map.put("missing", 3) ?: -2)
    println(map.remove("missing") ?: -3)
    println(map.remove("missing") ?: -4)
    map.putAll(mapOf("from" to 4))
    println(map.keys.sorted())
    println(map.values.toList().map { it ?: -5 }.sorted())
    println(map.entries.map { "${it.key}:${it.value ?: -6}" }.sorted())
    map.clear()
    println(map.isEmpty())
}

private fun case_stdlib_kotlin_collections_n_hash() {
    val emptyMap = hashMapOf<String?, String?>()
    emptyMap[null] = null
    println(emptyMap.size)
    println(emptyMap.containsKey(null))

    val map = hashMapOf("a" to 1, "a" to 2, "b" to 3)
    println(map.size)
    println(map["a"])
    println(map["b"])

    val pairs = arrayOf("c" to 4, "d" to 5)
    val spreadMap = hashMapOf<String, Int>(*pairs)
    println(spreadMap.size)
    println(spreadMap["d"])

    val emptySet = hashSetOf<String?>()
    emptySet.add(null)
    emptySet.add(null)
    println(emptySet.size)

    val set = hashSetOf(1, 2, 2)
    println(set.size)
    println(set.contains(2))

    val elements = arrayOf(3, 4, 4)
    val spreadSet = hashSetOf<Int>(*elements)
    println(spreadSet.size)
    println(emptyMap !== hashMapOf<String?, String?>())
    println(emptySet !== hashSetOf<String?>())
}

private fun case_stdlib_kotlin_collections_n_linked() {
    val firstEmpty = linkedSetOf<String>()
    val secondEmpty = linkedSetOf<String>()
    firstEmpty.add("only-first")
    println(secondEmpty)

    val setElements = arrayOf(1, 2, 1)
    println(linkedSetOf(*setElements))
    println(linkedSetOf<String?>(null, "a", null))

    val pairs = arrayOf("x" to 3, "y" to 4, "x" to 5)
    val spreadMap = linkedMapOf(*pairs)
    println(spreadMap)
    println(linkedMapOf<String?, Int?>(null to null, "a" to 1, "a" to 2))
    println(spreadMap.keys.toList())
}

// KSP-957: exercise generic Iterable and Map on-family APIs, including action
// order and the identity-preserving return contract.
private fun case_stdlib_kotlin_collections_n_on() {
    val iterable: Iterable<Int> = listOf(10, 20, 30)

    var iterableTrace = ""
    val iterableResult = iterable.onEach { value -> iterableTrace += "$value;" }
    println(iterableTrace)
    println(iterableResult === iterable)

    var iterableIndexedTrace = ""
    val iterableIndexedResult = iterable.onEachIndexed { index, value ->
        iterableIndexedTrace += "$index:$value;"
    }
    println(iterableIndexedTrace)
    println(iterableIndexedResult === iterable)

    val map: Map<String, Int> = linkedMapOf("a" to 1, "b" to 2)

    var mapTrace = ""
    val mapResult = map.onEach { entry -> mapTrace += "${entry.key}=${entry.value};" }
    println(mapTrace)
    println(mapResult === map)

    var mapIndexedTrace = ""
    val mapIndexedResult = map.onEachIndexed { index, entry ->
        mapIndexedTrace += "$index:${entry.key}=${entry.value};"
    }
    println(mapIndexedTrace)
    println(mapIndexedResult === map)
}

fun main() {
    println("=== stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n ===")
    case_stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n()
    println("=== stdlib_kotlin_collections_ArrayDeque_n_n ===")
    case_stdlib_kotlin_collections_ArrayDeque_n_n()
    println("=== stdlib_kotlin_collections_ArrayList_ArrayList_n ===")
    case_stdlib_kotlin_collections_ArrayList_ArrayList_n()
    println("=== stdlib_kotlin_collections_HashMap_HashMap_n ===")
    case_stdlib_kotlin_collections_HashMap_HashMap_n()
    println("=== stdlib_kotlin_collections_HashSet_HashSet_n ===")
    case_stdlib_kotlin_collections_HashSet_HashSet_n()
    println("=== stdlib_kotlin_collections_HashSet_n_n ===")
    case_stdlib_kotlin_collections_HashSet_n_n()
    println("=== stdlib_kotlin_collections_IndexedValue_IndexedValue_n ===")
    case_stdlib_kotlin_collections_IndexedValue_IndexedValue_n()
    println("=== stdlib_kotlin_collections_Iterable_minus ===")
    case_stdlib_kotlin_collections_Iterable_minus()
    println("=== stdlib_kotlin_collections_List_n ===")
    case_stdlib_kotlin_collections_List_n()
    println("=== stdlib_kotlin_collections_Map_any ===")
    case_stdlib_kotlin_collections_Map_any()
    println("=== stdlib_kotlin_collections_Map_count ===")
    case_stdlib_kotlin_collections_Map_count()
    println("=== stdlib_kotlin_collections_Map_filter ===")
    case_stdlib_kotlin_collections_Map_filter()
    println("=== stdlib_kotlin_collections_Map_get ===")
    case_stdlib_kotlin_collections_Map_get()
    println("=== stdlib_kotlin_collections_Map_none ===")
    case_stdlib_kotlin_collections_Map_none()
    println("=== stdlib_kotlin_collections_MutableIterable_MutableIterable_n ===")
    case_stdlib_kotlin_collections_MutableIterable_MutableIterable_n()
    println("=== stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n ===")
    case_stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n()
    println("=== stdlib_kotlin_collections_MutableMap_n ===")
    case_stdlib_kotlin_collections_MutableMap_n()
    println("=== stdlib_kotlin_collections_Sequence_n ===")
    case_stdlib_kotlin_collections_Sequence_n()
    println("=== stdlib_kotlin_collections_Set_n ===")
    case_stdlib_kotlin_collections_Set_n()
    println("=== stdlib_kotlin_collections_n_ArrayList ===")
    case_stdlib_kotlin_collections_n_ArrayList()
    println("=== stdlib_kotlin_collections_n_HashMap ===")
    case_stdlib_kotlin_collections_n_HashMap()
    println("=== stdlib_kotlin_collections_n_HashSet ===")
    case_stdlib_kotlin_collections_n_HashSet()
    println("=== stdlib_kotlin_collections_n_List_interface ===")
    case_stdlib_kotlin_collections_n_List_interface()
    println("=== stdlib_kotlin_collections_n_MutableList ===")
    case_stdlib_kotlin_collections_n_MutableList()
    println("=== stdlib_kotlin_collections_n_MutableMap ===")
    case_stdlib_kotlin_collections_n_MutableMap()
    println("=== stdlib_kotlin_collections_n_hash ===")
    case_stdlib_kotlin_collections_n_hash()
    println("=== stdlib_kotlin_collections_n_linked ===")
    case_stdlib_kotlin_collections_n_linked()
    println("=== stdlib_kotlin_collections_n_on ===")
    case_stdlib_kotlin_collections_n_on()
}
