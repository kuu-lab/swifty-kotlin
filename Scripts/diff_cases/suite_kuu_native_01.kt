private fun case_kuu1142_private_use_surrogate_collision() {
    println(StringBuilder("\uE000")[0].code)
    println("\uE000"[0].code)
    val text = "\uE000\uE7FF\uE800\uD800x\uDFFF\uD800\uDC00"
    println(text.length)
    for (ch in text) println(ch.code)
    val builder = StringBuilder(text)
    println(builder.length)
    for (ch in builder.toString()) println(ch.code)
    println("\uD800".compareTo("\uE000"))
    println("\uD800\uDC00" < "\uE000")
    println(text.replace("\uE000", "a")[3].code)
    println(text.replace("\uE800", "b")[3].code)
    println(text.indexOf('\uD800'))
    println(text.indexOf('\uE800'))
    println("\uE800\uE000")
    val raw = """"""
    println(raw.length)
    println(raw[0].code)
    println(raw[1].code)
    println("$raw\uE800".length)
    val privateUse = "\uE000\uE7FF\uE800"
    println(privateUse.encodeToByteArray().decodeToString() == privateUse)
    println(listOf(privateUse).toString().length)
    println('\uE800'.toString().length)
    println('\uD800'.toString()[0].code)
    println(listOf('\uE800', '\uE000').toString().length)
    println("[%3s]".format("\uE800").length)
    println("[%3c]".format('\uE800').length)
    println("%h".format("\uE800"))
    println("\uD800\uE000".replace('\uD800', 'z'))
    println("\uD800\uE000".replaceFirst("\uE000", "z")[0].code)
}

// KUU-1326: Throwable API parity with Kotlin/JVM.
private fun case_kuu1326_no_when_branch_matched_exception() {
    val cause = RuntimeException("cause")
    println(NoWhenBranchMatchedException().message)
    println(NoWhenBranchMatchedException(null as String?).message)
    println(NoWhenBranchMatchedException("missing").message)
    val withCause = NoWhenBranchMatchedException(null, cause)
    println(withCause.message)
    println(withCause.cause === cause)
    val explicitMessage = NoWhenBranchMatchedException("explicit", cause)
    println(explicitMessage.message)
    println(explicitMessage.cause === cause)
    val causeOnly = NoWhenBranchMatchedException(cause)
    println(causeOnly.message)
    println(causeOnly.cause === cause)
    println(NoWhenBranchMatchedException(null as Throwable?).message)
    println(NoWhenBranchMatchedException(null, null).cause == null)
}

// KUU-1326: Throwable API parity with Kotlin/JVM.
private fun case_kuu1326_throwable_suppressed_array() {
    val primary: Throwable = RuntimeException("primary")
    val empty: Array<Throwable> = primary.suppressed
    println(empty.size)
    val first = IllegalStateException("first")
    primary.addSuppressed(first)
    val snapshot: Array<Throwable> = primary.suppressed
    println(snapshot.size)
    println(snapshot[0] === first)
    snapshot[0] = Exception("replacement")
    println(primary.suppressed[0].message)
    primary.addSuppressed(IllegalArgumentException("second"))
    println(snapshot.size)
    println(primary.suppressed.size)
    println(primary.suppressed[1].message)
    println(primary.getSuppressed().size)
    println(primary.suppressedExceptions.size)
    println(RuntimeException("subtype").suppressed.size)
}

// KUU-1366: ArrayDeque<E> : AbstractMutableList<E> — collection extensions,
// member iterator(), `is` checks, and interface dispatch all agree with JVM.

private fun case_kuu1366_arraydeque_list_hierarchy() {
    val d = ArrayDeque(listOf(1, 2, 3))

    // Collection extensions that failed to resolve while ArrayDeque had no supertype.
    println(d.toList())
    println(d.map { it * 2 })
    println(d.singleOrNull() ?: "not-single")
    println(ArrayDeque(listOf(7)).singleOrNull())

    // Member iterator() and static-type for-in.
    println(d.iterator().next())
    val buf = StringBuilder()
    for (x in d) buf.append(x).append(';')
    println(buf.toString())

    // Static `is` checks fold through the declared hierarchy.
    println(d is List<Int>)
    println(d is Collection<Int>)
    println(d is MutableList<Int>)
    println(d is Iterable<Int>)

    // MutableList-typed receivers dispatch to deque members.
    val m: MutableList<Int> = d
    m[0] = 0
    m.add(1, 9)
    println(m.removeAt(2))
    println(d.toList())
    println(m.removeFirst())
    println(m.removeLast())
    println(m.first())
    println(m.toList())
}

// KUU-1390: upstream Kotlin has no `HexFormat.Number` companion preset; the
// supported spelling for a "0x"-prefixed number format is the `number` DSL
// (`HexFormat { number.prefix = "0x" }`). This case pins JVM parity for that
// path — the exact output the missing-preset report was after ("0x000000ff").
private fun case_kuu1390_hexformat_number_dsl() {
    val numberFormat = HexFormat { number.prefix = "0x" }

    // Int.toHexString keeps full 8-digit padding after the "0x" prefix.
    println(255.toHexString(numberFormat))          // 0x000000ff
    println(0.toHexString(numberFormat))            // 0x00000000
    println((-1).toHexString(numberFormat))         // 0xffffffff

    // Long.toHexString keeps full 16-digit padding.
    println(255L.toHexString(numberFormat))         // 0x00000000000000ff

    // Parsing strips the required "0x" prefix (case-insensitive).
    println("0xff".hexToInt(numberFormat))          // 255
    println("0XFF".hexToInt(numberFormat))          // 255
    println("0x000000ff".hexToInt(numberFormat))    // 255
    println("0xffffffffffffffff".hexToLong(numberFormat))  // -1
}

private fun case_kuu3907_filterto_arraylist_capacity_destination() {
    // KUU-3907: a capacity-only constructor destination left the element type
    // parameter unfixed; the `C : MutableCollection<in T>` bound must steer it
    // to the concrete ArrayList<String> rather than a stale type variable.
    val list = listOf("a", "bb").filterTo(ArrayList(1)) { it.isNotEmpty() }
    val typed: ArrayList<String> = list
    println(typed)

    val mutable: MutableList<String> = listOf("x").filterTo(ArrayList(2)) { true }
    println(mutable)

    // ktor-utils StringValues.kt shape: destination stored through MutableMap.set.
    val values = mutableMapOf<String, MutableList<String>>()
    for (entry in mapOf("k" to listOf("v1", "v2")).entries) {
        val kept = entry.value.filterTo(ArrayList(entry.value.size)) { it.isNotEmpty() }
        values[entry.key] = kept
    }
    println(values)

    // Other receivers and HOFs sharing the `C : MutableCollection<in T>` bound.
    println(sequenceOf(1, 2, 3).filterTo(ArrayList(2)) { it > 1 })
    println(arrayOf("p", "q").mapTo(ArrayList(2)) { it + it })
    println(listOf("a", null, "b").filterNotNullTo(ArrayList(3)))
    println(listOf(5, 6).filterNotTo(ArrayList(1)) { it > 5 })
}

// KUU-4026: removeIf resolves on JVM as the java.util.Collection default
// method, so it must be available on every MutableCollection receiver —
// MutableList, MutableSet, and the MutableMap entries/keys/values views —
// removing through MutableIterator.remove and returning whether the
// collection changed.
private fun case_kuu4026_mutable_collection_remove_if() {
    val l = mutableListOf(1, 2, 3, 4)
    println(l.removeIf { it % 2 == 0 })
    println(l)
    println(l.removeIf { it > 10 })

    val s = mutableSetOf(1, 2, 3, 4)
    println(s.removeIf { it % 2 == 0 })
    println(s)

    val ls = linkedSetOf(1, 2, 3, 4)
    println(ls.removeIf { it < 3 })
    println(ls)

    val m = mutableMapOf(1 to "a", 2 to "b", 3 to "c")
    println(m.entries.removeIf { it.key == 2 })
    println(m)
    println(m.keys.removeIf { it == 1 })
    println(m)
    println(m.values.removeIf { it == "c" })
    println(m)

    val ll = java.util.LinkedList<Int>()
    ll.add(1)
    ll.add(2)
    ll.add(3)
    println(ll.removeIf { it == 2 })
    println(ll)

    val dq = ArrayDeque<Int>()
    dq.add(1)
    dq.add(2)
    dq.add(3)
    println(dq.removeIf { it == 2 })
    println(dq)

    val typed: MutableCollection<Int> = mutableListOf(5, 6, 7)
    println(typed.removeIf { it < 7 })
    println(typed)
}

private fun case_kuu4100_tocollection_arraydeque_destination() {
    println(listOf(1, 2).toCollection(ArrayDeque()))
    println(listOf(3, 4).toCollection(ArrayDeque<Int>()))
    println(listOf(5).toCollection(ArrayDeque(4)))
    println(listOf(6, 7).toCollection(mutableListOf()))
    println(listOf(8).toCollection(ArrayList()))
    println(sequenceOf(9, 10).toCollection(ArrayDeque()))
    val named: ArrayDeque<Int> = listOf(11, 12).toCollection(ArrayDeque())
    println(named)
}

private fun case_kuu4392_destination_factory_inference() {
    // KUU-4392: argument-less destination factories must infer their type
    // arguments from the enclosing `C : MutableCollection<in T>` /
    // `M : MutableMap<in K, in V>` bound like kotlinc.
    println(listOf(1, null, 3).filterNotNullTo(mutableListOf()))
    println(listOf(1, 2, 3).filterNotNullTo(mutableListOf()))
    println(listOf(1, null, 3).filterNotNullTo(mutableSetOf()))
    println(listOf(1, null, 3).filterNotNullTo(ArrayDeque()))
    val nullable: List<Int?> = listOf(4, null, 6)
    println(nullable.filterNotNullTo(mutableListOf()))
    println(sequenceOf(1, null, 2).filterNotNullTo(mutableListOf()).toList())

    val map = mapOf(1 to "a", 2 to "b", 3 to "c")
    println(map.filterTo(mutableMapOf()) { it.key > 1 })
    println(map.filterNotTo(mutableMapOf()) { it.key > 1 })

    println(listOf(1, 2).mapTo(mutableListOf()) { it })
    println(listOf(1, 2).filterTo(mutableListOf()) { true })
    println(listOf(1, 2).flatMapTo(mutableListOf()) { listOf(it) })
    println(listOf("a", "b").associateTo(mutableMapOf()) { it to it.length })
}

// KUU-4447: MutableMap.entries.remove(e) must use Entry equality (key AND
// value), matching contains() — not require the entry object to originate
// from the same map. JVM EntrySet.remove uses matchValue=true.
private fun case_kuu4447_map_entries_remove_equivalent() {
    val m = mutableMapOf("b" to 3, "c" to 4)
    println(m.entries.remove(m.entries.first { it.key == "b" }))
    println(m)

    // Equivalent entry from a different map removes the pair.
    val foreign = mutableMapOf("c" to 4).entries.first()
    println(m.entries.remove(foreign))
    println(m)

    // Same key, different value must NOT remove.
    val m2 = mutableMapOf("x" to 1)
    val wrongValue = mutableMapOf("x" to 9).entries.first()
    println(m2.entries.remove(wrongValue))
    println(m2)

    // Detached read-only Map.Entry also removes by equality.
    val m3 = mutableMapOf("k" to "v")
    val detached = mapOf("k" to "v").entries.first()
    println(m3.entries.remove(detached))
    println(m3)

    // removeAll driven by a foreign entries set.
    val a = mutableMapOf("p" to 1, "q" to 2)
    val b = mutableMapOf("p" to 1)
    println(a.entries.removeAll(b.entries))
    println(a)
}

// KUU-4448: every constructor form declared by the bundled collection
// classes must keep compiling — the Sema viability probe added for the
// arity fix must not reject valid calls.
private fun case_kuu4448_collection_ctor_valid() {
    println(ArrayList<Int>().size)
    println(ArrayList<Int>(10).size)
    println(ArrayList(listOf(1, 2, 3)).size)
    println(ArrayList<String>(listOf("a")).size)
    println(HashSet<Int>().size)
    println(HashSet<Int>(16).size)
    println(HashSet<Int>(16, 0.5f).size)
    println(HashSet(listOf("a", "b")).size)
    println(LinkedHashSet<Int>().size)
    println(LinkedHashSet<Int>(4).size)
    println(LinkedHashSet(listOf(7, 8)).size)
    println(HashMap<String, Int>().size)
    println(HashMap<String, Int>(8).size)
    println(HashMap<String, Int>(8, 0.5f).size)
    println(HashMap(mapOf("a" to 1, "b" to 2)).size)
    println(LinkedHashMap<String, Int>().size)
    println(LinkedHashMap<String, Int>(8).size)
    println(LinkedHashMap<String, Int>(8, 0.5f).size)
    println(LinkedHashMap(mapOf("b" to 2)).size)
    val a: ArrayList<String> = ArrayList()
    val h: HashMap<Int, String> = HashMap()
    println(a.size + h.size)
}

// KUU-4458: `x[if (c) a else b] = v` must parse as an indexed `set`, not
// degrade into a val reassignment of the if-branch variable.
private fun case_kuu4458_indexed_set_if_expr() {
    val a = IntArray(3)
    val i = 1
    a[if (i < 0) 0 else i] = 9
    println(a.toList())

    val l = mutableListOf(0, 0, 0)
    l[if (true) 0 else 1] = 7
    println(l)

    // A `<` comparison as the index exercises the same assign-operator scan.
    val m = mutableMapOf<Boolean, Int>()
    m[i < 0] = 3
    println(m)

    a[if (i > 5) 0 else i] += 2
    println(a.toList())
}

// KUU-4578: `by mapOf()` has no arguments to pin the factory type parameters;
// the delegate convention (Map.getValue's `V1 : V` bound) must still infer
// K = String and V = property type, matching kotlinc.
private fun case_kuu4578_map_factory_delegate_inference() {
    try {
        val w: Int by mapOf()
        println(w)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        val s: String by mapOf()
        println(s)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

// KUU-4593: A definitely-null `!!` operand must throw NullPointerException,
// not KotlinNothingValueException.
private fun case_kuu4593_definitely_null_assertion_npe() {
    var nn: String? = "hello"
    nn = null
    try {
        println(nn!!.length)
    } catch (e: NullPointerException) {
        println("npe")
    }
}

// KUU-4594: a `List<Int>` heap-polluted into `List<String>` through an
// unchecked generic cast must throw ClassCastException when an element is read
// through a typed member call (`[0]` / `get`) or claimed by the for-loop
// iterator as String — not silently print `null`. Valid generic reads and
// primitive-element iteration must keep working.
private fun case_kuu4594_erased_generic_member_result() {
    val li: Any = listOf(1, 2, 3)
    @Suppress("UNCHECKED_CAST")
    val unchecked = li as List<String>

    println("size:${unchecked.size}")
    println("index:" + try { val s: String = unchecked[0]; "ok:$s" } catch (e: ClassCastException) { "CCE" })
    println("get:" + try { val s: String = unchecked.get(0); "ok:$s" } catch (e: ClassCastException) { "CCE" })
    println("iter:" + try { var acc = ""; for (s in unchecked) { acc += s }; "ok:$acc" } catch (e: ClassCastException) { "CCE" })

    // Valid String lists keep working through the same paths.
    val ok: Any = listOf("a", "b")
    @Suppress("UNCHECKED_CAST")
    val checked = ok as List<String>
    println("valid-index:${checked[0]}")
    println("valid-get:${checked.get(1)}")
    println("valid-iter:" + try { var acc = ""; for (s in checked) { acc += s }; "ok:$acc" } catch (e: ClassCastException) { "CCE" })

    // Primitive element iteration is unaffected by the reference-type claim.
    var sum = 0
    for (i in listOf(1, 2, 3)) { sum += i }
    println("int-sum:$sum")
}

// KUU-4595: inside a local class (or object literal), an initializer that
// calls an expression-bodied member function used to see the header's `Any`
// return placeholder instead of the inferred return type.
private fun case_kuu4595_local_class_member_return_inference() {
    class Annotated {
        val x: String = computed()
        private fun computed() = "c-x"
    }

    class LazyBox {
        val x: String by lazy { computed() }
        fun computed() = "c-lazy"
    }

    class Inferred {
        val x = computed()
        fun computed() = "c-inf"
    }

    class Indirect {
        val y: String = via()
        fun via() = seed
        val seed = "c-seed"
    }

    val obj = object {
        val x: String = computed()
        fun computed() = "o-x"
    }

    println(Annotated().x)
    println(LazyBox().x)
    println(Inferred().x.length)
    println(Indirect().y)
    println(obj.x)
}

private fun case_kuu626_string_compareto_utf16_surrogate_order() {
    // Build U+10000 from its UTF-16 surrogate pair and compare it with U+E000.
    // The values match the raw characters in the issue while avoiding source
    // encoding differences in the compiler test harness.
    val supplementary = "\uD800\uDC00"
    val bmp = 0xE000.toChar().toString()

    println(supplementary.compareTo(bmp))
    println(supplementary < bmp)
    println(bmp.compareTo(supplementary))
    println(bmp > supplementary)
}

// KUU-627: List.get and ArrayList.get must throw for an out-of-range index.
private fun case_kuu627_list_get_out_of_bounds() {
    try {
        val list = listOf(1, 2, 3)
        println(list[5])
        println("missing-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-list")
    }

    try {
        val arrayList = arrayListOf("x")
        println(arrayList[9])
        println("missing-array-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-array-list")
    }
}

// KUU-960: collection HOF lambdas must accept nullable results.
// Transform/selector contracts like (T) -> R have an unbounded R, so a
// nullable lambda body (e.g. Throwable.message: String?) is legal and the
// inferred element type keeps its nullability.

private fun case_kuu960_collection_hof_nullable_lambda_result() {
    val cause = IllegalStateException("cause")
    cause.addSuppressed(IllegalArgumentException("other"))
    val suppressed: List<Throwable> = cause.suppressedExceptions

    // Minimal repro: previously rejected with KSWIFTK-TYPE-0001.
    println(suppressed.map { it.message })
    println(suppressed.map { it.cause })

    // Same unbounded-result transform contract on sibling HOFs.
    println(suppressed.mapIndexed { index, e -> "$index:${e.message}" })
    println(suppressed.groupBy { it.message }.keys)
    println(suppressed.sortedBy { it.message }.map { it.message })
    println(suppressed.associateBy { it.message }.keys)
    println(suppressed.associateWith { it.message }.keys)
    println(suppressed.zip(listOf(1)) { e, i -> "${e.message}:$i" })
    println(suppressed.sortedWith(compareBy<Throwable> { it.message }).map { it.message })

    // Nullable element type is preserved by inference.
    val names: List<String?> = suppressed.map { it.message }
    println(names)
}

private fun case_kuu_1431_nested_implicit_it() {
    // KUU-1431: a nested implicit `it` must bind to the innermost lambda's
    // implicit parameter, not the enclosing lambda's same-named one. The
    // array-constructor init and `repeat` action lambdas are inlined into
    // the enclosing instruction stream, which is where the misbinding
    // showed up ([7, 7, 7, 7] for the first case before the fix).
    listOf(1).forEach {
        println(ByteArray(4) { (it * 7).toByte() }.toList())
    }
    listOf("x").forEach {
        repeat(3) { println(it) }
    }
    // Outer `it` is a String here; the inner `it` must still be the Int index.
    listOf("a").forEach {
        println(IntArray(2) { it }.toList())
    }
    // Inner explicit param: bare `it` still reaches the OUTER element.
    listOf(5).forEach {
        println(IntArray(3) { idx -> idx + it }.toList())
    }
    // Same-name explicit params at both levels: inner `x` shadows outer `x`.
    listOf(10).forEach { x ->
        println(IntArray(3) { x -> x + 1 }.toList())
        println(x)
    }
    // Top-level inlined init with no enclosing lambda.
    println(IntArray(3) { it * 2 }.toList())
    // Three levels: forEach -> repeat -> IntArray init.
    listOf(2).forEach {
        repeat(2) {
            println(IntArray(2) { it }.toList())
        }
    }
    listOf(9).forEach {
        println(IntArray(2) { it }.map { v -> v + 1 })
    }
}

private fun case_kuu_2072_result_equals_hashcode() {
    val success = Result.success(42)
    val equalSuccess = Result.success(42)
    val differentSuccess = Result.success(43)
    val successAsAny: Any = success
    val equalSuccessAsAny: Any = equalSuccess

    val exception = IllegalStateException("failure")
    val failure = Result.failure<Int>(exception)
    val equalFailure = Result.failure<Int>(exception)
    val differentFailure = Result.failure<Int>(IllegalStateException("failure"))

    println(success == equalSuccess)
    println(success.equals(equalSuccess))
    println(successAsAny == equalSuccessAsAny)
    println(success != differentSuccess)
    println(success != failure)
    println(failure == equalFailure)
    println(failure != differentFailure)
    println(success.hashCode())
    println(Result.success("abc").hashCode())
    println(Result.success<Int?>(null).hashCode())
    println(failure.hashCode() == exception.hashCode())
}

// KUU-2852: boxed floating-point equality treats NaN payload variants as equal.
private fun case_kuu_2852_boxed_nan_equals() {
    val a = Double.NaN
    val b = Double.fromBits(0xFFF80000L shl 32)
    println(a.compareTo(b))
    println(a.equals(b))
    val ba: Any = a
    val bb: Any = b
    println(ba == bb)
    println(bb.equals(ba))

    val payload = Double.fromBits(0x7FF8000000000001L)
    val payloadBox: Any = payload
    println(ba == payloadBox)

    val floatA = Float.fromBits(0x7FC00001)
    val floatB = Float.fromBits(Int.MIN_VALUE + 0x7FC00042)
    val floatBoxA: Any = floatA
    val floatBoxB: Any = floatB
    println(floatA.equals(floatB))
    println(floatBoxA == floatBoxB)

    println(a == b)
    println((-0.0).equals(0.0))
    val negativeZero: Any = -0.0
    val positiveZero: Any = 0.0
    println(negativeZero == positiveZero)
}

private fun case_kuu_2869_unsigned_small_ranges() {
    for (i in 1u.toUByte() until 5u.toUByte()) print(i)
    println()
    for (i in 1u.toUShort() until 5u.toUShort()) print(i)
    println()

    for (i in 1u.toUByte()..5u.toUByte()) print(i)
    println()
    for (i in 1u.toUShort()..5u.toUShort()) print(i)
    println()

    for (i in 5u.toUByte() downTo 1u.toUByte()) print(i)
    println()
    for (i in 5u.toUShort() downTo 1u.toUShort()) print(i)
    println()

    for (i in 1u.toUByte()..<6u.toUByte() step 2) print(i)
    println()
    for (i in 1u.toUShort()..<6u.toUShort() step 2) print(i)
    println()
    for (i in 5u.toUByte() downTo 1u.toUByte() step 2) print(i)
    println()
    for (i in 5u.toUShort() downTo 1u.toUShort() step 2) print(i)
    println()
}

private fun case_kuu_3123_mutable_map_java8_defaults() {
    val map = mutableMapOf("a" to 1)
    println(map.merge("a", 10) { old, new -> old + new })
    println(map.merge("b", 10) { old, new -> old + new })
    println(map.computeIfAbsent("c") { 3 })
    println(map.computeIfAbsent("a") { 99 })
    println(map.computeIfPresent("a") { _, value -> value + 1 })
    println(map.computeIfPresent("missing") { _, value -> value + 1 })
    println(map.putIfAbsent("a", 9))
    println(map.putIfAbsent("d", 4))
    println(map.getOrDefault("missing", 5))
    println(map.getOrDefault("a", 5))

    val nullable = mutableMapOf("null" to null, "old" to "value")
    println(nullable.getOrDefault("null", "fallback"))
    println(nullable.computeIfPresent("null") { _, _ -> "unexpected" })
    println(nullable.containsKey("null"))
    println(nullable.computeIfAbsent("null") { "created" })
    println(nullable.putIfAbsent("null", "ignored"))
    println(nullable.merge("null", "next") { _, _ -> null })
    println(nullable.containsKey("null"))
    println(nullable.computeIfPresent("old") { _, _ -> null })
    println(nullable.getOrDefault("old", "fallback"))
}

private fun case_kuu_3126_list_get_safe_call_chain() {
    val l: List<Int>? = listOf(1)
    println(l?.get(0))
    println(l?.get(0)?.plus(1))
    val deep: Map<String, List<Map<Int, String>>> =
        mapOf("k" to listOf(mapOf(1 to "v")))
    println(deep["k"]?.get(0)?.get(1))
    // Same receiver shape through the sibling members gated by the fix.
    println(l?.indexOf(1)?.inc())
    println(l?.subList(0, 1)?.get(0)?.plus(5))
    val ml: MutableList<Int>? = mutableListOf(4)
    println(ml?.get(0)?.plus(1))
    val li: List<Int> = listOf(2)
    val x: Int = li.get(0)
    println(x + li.get(0).plus(3))
}

// KUU-3131: `map[key] += value` on MutableMap receivers must resolve the
// `MutableMap<K, V>.set` extension for the write-back half of the compound
// assignment; the `get` element type (V?) is nullable, so the result type fed
// into `set` has to keep K/V substituted from the concrete receiver.
// Pinned upstream program:
// https://github.com/JetBrains/kotlin/blob/679366a83f/compiler/testData/codegen/box/operatorConventions/kt14227.kt
private fun case_kuu_3131_map_compound_assign() {
    val m = HashMap<String, String>()
    m["a"] = "A"
    m["a"] += "B"
    println(m["a"])

    val viaInterface: MutableMap<String, String> = HashMap()
    viaInterface["x"] = "1"
    viaInterface["x"] += "2"
    println(viaInterface["x"])

    val factory: MutableMap<String, String> = mutableMapOf()
    factory["k"] = "p"
    factory["k"] += "q"
    println(factory["k"])

    val linked = LinkedHashMap<String, String>()
    linked["z"] = "L"
    linked["z"] += "M"
    println(linked["z"])
}

// KUU-3232: a branch whose value is a bare class name denotes the companion
// object, so member lookup on the joined type must resolve companion members.
private fun case_kuu_3232_control_flow_class_name_companion() {
    val t = try { ULong } finally { }
    println(t.MAX_VALUE)
    println((try { ULong } finally { }).MIN_VALUE)

    val c = try { ULong } catch (e: Exception) { ULong }
    println(c.MAX_VALUE)

    val i = if (true) ULong else ULong
    println(i.MAX_VALUE)

    val w = when (1) { 1 -> ULong; else -> ULong }
    println(w.MIN_VALUE)

    println((null ?: ULong).MAX_VALUE)

    val d = UInt
    println(d.MAX_VALUE)
    val di = if (false) UInt else UInt
    println(di.MAX_VALUE)
}

// KUU-3395: resolve a scope-function call inside an explicit sumOf selector lambda.
private fun case_kuu_3395_sumof_run_inside_selector() {
    val values = listOf(1, 2)
    println(values.sumOf { x -> run { x } })
}

fun main() {
    println("=== kuu1142_private_use_surrogate_collision ===")
    case_kuu1142_private_use_surrogate_collision()
    println("=== kuu1326_no_when_branch_matched_exception ===")
    case_kuu1326_no_when_branch_matched_exception()
    println("=== kuu1326_throwable_suppressed_array ===")
    case_kuu1326_throwable_suppressed_array()
    println("=== kuu1366_arraydeque_list_hierarchy ===")
    case_kuu1366_arraydeque_list_hierarchy()
    println("=== kuu1390_hexformat_number_dsl ===")
    case_kuu1390_hexformat_number_dsl()
    println("=== kuu3907_filterto_arraylist_capacity_destination ===")
    case_kuu3907_filterto_arraylist_capacity_destination()
    println("=== kuu4026_mutable_collection_remove_if ===")
    case_kuu4026_mutable_collection_remove_if()
    println("=== kuu4100_tocollection_arraydeque_destination ===")
    case_kuu4100_tocollection_arraydeque_destination()
    println("=== kuu4392_destination_factory_inference ===")
    case_kuu4392_destination_factory_inference()
    println("=== kuu4447_map_entries_remove_equivalent ===")
    case_kuu4447_map_entries_remove_equivalent()
    println("=== kuu4448_collection_ctor_valid ===")
    case_kuu4448_collection_ctor_valid()
    println("=== kuu4458_indexed_set_if_expr ===")
    case_kuu4458_indexed_set_if_expr()
    println("=== kuu4578_map_factory_delegate_inference ===")
    case_kuu4578_map_factory_delegate_inference()
    println("=== kuu4593_definitely_null_assertion_npe ===")
    case_kuu4593_definitely_null_assertion_npe()
    println("=== kuu4594_erased_generic_member_result ===")
    case_kuu4594_erased_generic_member_result()
    println("=== kuu4595_local_class_member_return_inference ===")
    case_kuu4595_local_class_member_return_inference()
    println("=== kuu626_string_compareto_utf16_surrogate_order ===")
    case_kuu626_string_compareto_utf16_surrogate_order()
    println("=== kuu627_list_get_out_of_bounds ===")
    case_kuu627_list_get_out_of_bounds()
    println("=== kuu960_collection_hof_nullable_lambda_result ===")
    case_kuu960_collection_hof_nullable_lambda_result()
    println("=== kuu_1431_nested_implicit_it ===")
    case_kuu_1431_nested_implicit_it()
    println("=== kuu_2072_result_equals_hashcode ===")
    case_kuu_2072_result_equals_hashcode()
    println("=== kuu_2852_boxed_nan_equals ===")
    case_kuu_2852_boxed_nan_equals()
    println("=== kuu_2869_unsigned_small_ranges ===")
    case_kuu_2869_unsigned_small_ranges()
    println("=== kuu_3123_mutable_map_java8_defaults ===")
    case_kuu_3123_mutable_map_java8_defaults()
    println("=== kuu_3126_list_get_safe_call_chain ===")
    case_kuu_3126_list_get_safe_call_chain()
    println("=== kuu_3131_map_compound_assign ===")
    case_kuu_3131_map_compound_assign()
    println("=== kuu_3232_control_flow_class_name_companion ===")
    case_kuu_3232_control_flow_class_name_companion()
    println("=== kuu_3395_sumof_run_inside_selector ===")
    case_kuu_3395_sumof_run_inside_selector()
}
