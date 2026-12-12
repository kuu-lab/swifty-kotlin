// KUU-3490: kotlin.Boolean implements Comparable<Boolean> on the JVM, so the
// member call and the relational operators must both resolve. Ordering is
// false < true.
private fun case_kuu_3490_boolean_compareto() {
    println(true.compareTo(false))
    println(false.compareTo(true))
    println(true.compareTo(true))
    println(false.compareTo(false))

    val t = true
    val f = false
    println(t.compareTo(f))
    println(f.compareTo(t))
    println(t > f)
    println(f < t)
    println(t >= t)
    println(f <= f)
    println(t < f)
    println(f > t)

    val c: Comparable<Boolean> = true
    println(c.compareTo(false))

    println(listOf(true, false, true, false).sorted())
    println(listOf(true, false).max())
    println(listOf(true, false).min())
    println(maxOf(true, false))
    println(minOf(true, false))
    println(listOf(true, false, true).sorted().joinToString(","))
}

private fun case_kuu_3491_array_join_to_string() {
    println(arrayOf(1, 2).joinToString())
    println(arrayOf("a", "b").joinToString("-"))

    val buffer = StringBuilder()
    arrayOf(1, 2).joinTo(buffer, ", ")
    println(buffer.toString())
}

// KUU-3537: kotlin.Cloneable and Array.clone() parity — on the JVM every
// array type implements java.lang.Cloneable, so `is`/`as` checks and the
// clone() extensions must agree on both compilers. Unsigned arrays are
// value classes on the JVM and are deliberately excluded.

private fun case_kuu_3537_cloneable() {
    val a = intArrayOf(1, 2, 3)
    val b: Cloneable = a as Cloneable
    println(a is Cloneable)
    println(b is Cloneable)

    // Runtime check through Any erasure.
    val anyA: Any = a
    println(anyA is Cloneable)

    val g = arrayOf("x", "y")
    println(g is Cloneable)
    val anyG: Any = g
    println(anyG is Cloneable)

    // A non-array value must not match.
    val notArray: Any = 7
    println(notArray is Cloneable)

    // clone() produces an independent copy with equal contents.
    val copy = a.clone()
    println(copy.contentToString())
    println(copy.contentEquals(a))
    copy[0] = 9
    println(a.contentToString())

    val gCopy = g.clone()
    println(gCopy.contentToString())
    println(gCopy.contentEquals(g))
}

// KUU-3566: `KotlinReflectionNotSupportedError` must resolve in a catch clause
// (previously KSWIFTK-SEMA-0085, "Unresolved exception type"). The former
// `::foo.getDelegate()` probe was dropped: KUU-3694 (#12067) deliberately
// answers the delegate on native while the JVM throws a reflective-access
// failure, and that divergence is pinned by kuu_3694_kproperty_getdelegate.kt.
private fun case_kuu_3566_reflection_not_supported() {
    try {
        throw KotlinReflectionNotSupportedError("boom")
    } catch (e: KotlinReflectionNotSupportedError) {
        println("OK")
    }
    try {
        throw KotlinReflectionNotSupportedError()
    } catch (e: OutOfMemoryError) {
        println("sibling-caught")
    } catch (e: Error) {
        println("parent-caught")
    }
}

// KUU-3604: sumOf on a direct listOf(...) receiver must infer the selector
// lambda's return type through a nested run { } block (regression coverage;
// the inference fix landed with KUU-3395, which used a val receiver).
private fun case_kuu_3604_sumof_run_selector() {
    println(listOf(1, 2).sumOf { x -> run { x } })
}

private fun case_kuu_3649_callref_primitive_arg() {
    // Callable-reference arguments crossing into the erased
    // `Any` member-bridge slot must be boxed: `Double` non-null bits
    // (incl. -0.0, whose bit pattern equals the null sentinel) and
    // `Long.MIN_VALUE` collide with the sentinel when passed raw
    // (KUU-3649).
    val reference: (Double?) -> String = Double?::toString
    val value: Double? = -0.0
    println(reference(null))
    println(reference(-0.0))
    println(reference(value))
    println(reference(1.5))
    val ref2: (Any) -> String = Any::toString
    println(ref2(true))
    println(ref2(3.14))
    val intRef: (Int?) -> String = Int?::toString
    println(intRef(null))
    println(intRef(42))
    val boolRef: (Boolean?) -> String = Boolean?::toString
    println(boolRef(null))
    println(boolRef(true))
    val longRef: (Long?) -> String = Long?::toString
    println(longRef(Long.MIN_VALUE))
}

// Positive control for KUU-3667: indexed writes that satisfy the key type keep
// working — MutableMap.set resolves the map writes, while array and mutable
// list receivers keep the member/intrinsic set path.
private fun case_kuu_3667_map_indexed_write_valid() {
    val m = HashMap<String, String>()
    m["a"] = "B"
    m["a"] += "C"
    val arr = intArrayOf(1, 2)
    arr[0] = 5
    var i = 1
    arr[i] = 6
    arr[0] += 2
    val l = mutableListOf(1)
    l[0] = 9
    println(m["a"])
    println(arr[0].toString() + arr[1].toString() + l[0].toString())
}

// Regression (KUU-3781): an expression-bodied anonymous function carrying a
// `context(...)` prefix and/or an extension receiver parses and evaluates
// like its block-bodied form. kswiftc previously rejected it with
// KSWIFTK-PARSE-0001 "Expected '{' for anonymous function body." while
// kotlinc accepts the same syntax.

private fun case_kuu_3781_context_anonymous_fun_expr_body() {
    val f = context(a: String) fun () = a
    val g = context(a: String) fun String.() = this + a
    val h = fun String.() = this + "!"

    val direct = f("O")
    val viaWith = with("") { "K".g() }
    val plain = "K".h()
    println(direct + viaWith + plain)
}

// Regression (KUU-3781): calling the stdlib `context(...) { }` scope
// function and `contextOf()` must not require
// @OptIn(ExperimentalContextParameters). kotlin-stdlib 2.4.20 carries no
// marker on these overloads; kswiftc's bundled copy still did and reported
// KSWIFTK-SEMA-OPT-IN on every `context(...) { }` call.

private fun case_kuu_3781_context_block_no_optin() {
    val out = context("O") {
        contextOf<String>() + "K"
    }
    println(out)
}

// KUU-3838: a function type may be an object literal's delegation specifier;
// it maps to the FunctionN interface like a named-class supertype.
private fun case_kuu_3838_object_literal_function_type_supertype() {
    val o: () -> Int = object : () -> Int {
        override fun invoke(): Int = 42
    }
    println(o())
    val p: (Int) -> String = object : (Int) -> String {
        override fun invoke(value: Int): String = "v$value"
    }
    println(p(7))
}

// KUU-3862: a statically `Iterable<T>`-typed receiver resolves the
// maxOf/minOf/maxOfOrNull/minOfOrNull selector overloads through the
// collection member fallback, which picked the first registered
// candidate. `Iterable.maxOfOrNull` registers the `(T) -> Double`
// overload before the generic `(T) -> R` one, so `xs.maxOfOrNull { it }`
// bound it and Int selector results were unboxed as Double bits
// (`3.0E-323` / `1.5E-323`). The selector's inferred return type must
// choose the matching overload.
private fun case_kuu_3862_iterable_maxofornull_selector() {
    val xs: Iterable<Int> = listOf(4, 5, 6)
    println(xs.maxOfOrNull { it })
    println(xs.minOfOrNull { it })
    println(xs.maxOf { it })
    println(xs.minOf { it })
    println(xs.maxOfOrNull { it.toDouble() })
    println(xs.minOfOrNull { it.toDouble() })
    println(xs.maxOfOrNull { it.toFloat() })
    println(xs.minOf { it.toFloat() })
    println(xs.maxOfOrNull { "x" })
    println(xs.minOfOrNull { "y" })
    println(xs.maxOf { it * 2 })
    println(listOf(1, 2, 3).asIterable().maxOfOrNull { it })
    println(listOf(1, 2, 3).asIterable().minOfOrNull { it })

    val mutable: MutableIterable<Int> = mutableListOf(3, 1, 2)
    println(mutable.maxOfOrNull { it })
    println(mutable.minOfOrNull { it })

    val strings: Iterable<String> = listOf("b", "a", "c")
    println(strings.maxOfOrNull { it })
    println(strings.minOfOrNull { it })

    val doubles: Iterable<Double> = listOf(4.0, 5.0, 6.0)
    println(doubles.maxOfOrNull { it })

    val intSelector = { x: Int -> x }
    val doubleSelector: (Int) -> Double = { x -> x.toDouble() }
    println(xs.maxOfOrNull(intSelector))
    println(xs.maxOfOrNull(doubleSelector))
}

// KUU-3875: a local class implementing a FunctionN interface — or declaring
// an `operator invoke` member at all — must still construct via `C()`. The
// invoke convention applies to instances, not to the class name.
private fun case_kuu_3875_local_class_function_supertype() {
    class Nominal : Function0<Int> {
        override fun invoke(): Int = 42
    }
    println(Nominal().invoke())
    println(Nominal()())

    class FnType : () -> Int {
        override fun invoke(): Int = 7
    }
    println(FnType().invoke())

    class Unary : (Int) -> String {
        override fun invoke(value: Int): String = "v$value"
    }
    println(Unary().invoke(5))

    class OperatorOnly {
        operator fun invoke(): Int = 9
    }
    println(OperatorOnly()())
}

// KUU-3997: java.lang.Math.toRadians must match the JDK bit-for-bit.
// The JDK evaluates degrees * (PI / 180); (degrees / 180) * PI differs in
// the last ulp for inputs like 1e10.
private fun case_kuu_3997_java_math_toradians() {
    val degrees = doubleArrayOf(
        0.0, 1.0, 45.0, 90.0, 123.456, 180.0, 360.0, -45.0,
        1e10, Double.MIN_VALUE, 1e-300, 359.999, 1e15
    )
    for (d in degrees) {
        println("$d -> " + Math.toRadians(d))
    }
    println(Math.toDegrees(Math.toRadians(123.456)))
}

// Regression for KUU-4006: an expression-bodied anonymous function inside a
// lambda body was rejected with KSWIFTK-SEMA-0426 "function 'anonymous' must
// have a body." The lambda statement probe tried the assignment parse first,
// which split `fun(): Int = it * it` at `=` and parsed the LHS as a bodiless
// anonymous function — leaking the diagnostic because lambda-body probes did
// not roll back failed speculations the way block/statement probes do.
private fun case_kuu_4006_lambda_expr_body_anonymous_function() {
    val funcs = Array(3) { fun(): Int = it * it }
    println(funcs[0]())
    println(funcs[2]())

    // Multi-statement lambda bodies keep the anonymous function as the
    // trailing expression value.
    val offset = 10
    val shifted = Array(2) {
        val base = it + offset
        fun(): Int = base * 2
    }
    println(shifted[1]())

    // Assignments in lambda bodies still parse as assignment statements.
    var acc = 0
    listOf(1, 2, 3).forEach { acc = acc + it }
    println(acc)

    val runResult = run { fun(): Int = 7 }
    println(runResult())

    val labeled = label@ fun(x: Int): Int = x + 1
    println(labeled(4))

    // Anonymous extension functions in statement position are not named
    // local functions either: `this` binds to the declared receiver.
    val ext = fun Int.(): Int = this + 1
    println(5.ext())
    val scaled = Array(3) { fun Int.(): Int = this * it }
    println(scaled[2].let { f -> 10.f() })

    listOf(1).forEach {
        fun Int.named(): Int = this + it
        println(1.named())
    }
}

// KUU-4019: java.util.Map replace-family members on bundled MutableMap.
private fun case_kuu_4019_mutable_map_replace() {
    val map = mutableMapOf("a" to 1)
    println(map.replace("a", 10))
    println(map.replace("missing", 99))
    println(map.replace("a", 10, 42))
    println(map.replace("a", 999, 77))
    println(map)

    val hash: HashMap<String, Int> = hashMapOf("x" to 1)
    println(hash.replace("x", 2))
    val linked: LinkedHashMap<String, Int> = linkedMapOf("y" to 3)
    println(linked.replace("y", 4))

    val all = mutableMapOf("a" to 1, "b" to 2)
    all.replaceAll { _, value -> value * 10 }
    println(all)

    val nullable = mutableMapOf<String, Int?>("null" to null, "old" to 1)
    println(nullable.replace("null", 5))
    println(nullable.replace("absent", 7))
    println(nullable.containsKey("absent"))
    println(nullable.replace("null", 5, 8))
    println(nullable.replace("absent", null, 9))
    println(nullable)
}

// KUU-4025: bundled hex API parity — Short/Byte and unsigned toHexString
// variants plus String.hexToByte.
private fun case_kuu_4025_hexformat_scalar_variants() {
    // Signed small receivers: fixed-width two's-complement digits.
    println(255.toShort().toHexString()) // 00ff
    println(255.toByte().toHexString()) // ff
    println((-1).toShort().toHexString()) // ffff
    println((-1).toByte().toHexString()) // ff
    println(0.toByte().toHexString()) // 00

    // Unsigned receivers.
    println(255u.toHexString()) // 000000ff
    println(255uL.toHexString()) // 00000000000000ff
    println(255.toUByte().toHexString()) // ff
    println(65535.toUShort().toHexString()) // ffff
    println(UInt.MAX_VALUE.toHexString()) // ffffffff
    println(ULong.MAX_VALUE.toHexString()) // ffffffffffffffff
    println(0u.toHexString()) // 00000000

    // NumberHexFormat options apply to the new receivers too.
    println(255.toByte().toHexString(HexFormat.UpperCase)) // FF
    val fmt = HexFormat { number { prefix = "0x"; removeLeadingZeros = true } }
    println(255.toShort().toHexString(fmt)) // 0xff
    println(255.toByte().toHexString(fmt)) // 0xff
    println(255u.toHexString(fmt)) // 0xff
    println(0.toUByte().toHexString(fmt)) // 0x0
    val padded = HexFormat { number { removeLeadingZeros = true; minLength = 4 } }
    println(255.toByte().toHexString(padded)) // 00ff
    println(255.toUShort().toHexString(padded)) // ffff

    // String.hexToByte rounds out the parser family.
    println("ff".hexToByte()) // -1
    println("80".hexToByte()) // -128
    println("ff".hexToByte().toHexString()) // ff
    println("ffffffff".hexToUInt().toHexString()) // ffffffff
}

private fun case_kuu_4409_local_fun_where() {
    fun <T> f(t: T): T where T : Comparable<T> = t
    fun <T> g(t: T): T
        where T : Comparable<T> {
        return t
    }
    fun <T> h(t: T) where T : Comparable<T> = t
    println(f(1))
    println(g("x"))
    println(h(2))
}

private fun case_kuu_565_implicit_mutable_list() {
    println(mutableListOf(1, 2, 3).apply { remove(1) })
    println(mutableListOf(10, 20, 30).apply { removeAll { it > 15 } })
    println(mutableListOf(10, 20, 30).apply { retainAll { it > 15 } })
    println(mutableListOf(1, 2, 3, 4).apply {
        val iter = iterator()
        while (iter.hasNext()) {
            if (iter.next() % 2 == 0) iter.remove()
        }
    })

    val list = mutableListOf(1, 2, 3)
    with(list) { remove(3) }
    println(list)
    list.run { removeAll { it == 1 } }
    println(list)
}

private fun case_kuu_575_range_value_semantics() {
    val intRange = 1..3
    val sameIntRange = 1..3
    val differentIntRange = 1..4
    val emptyIntRange = 5..2
    val otherEmptyIntRange = 10..0
    val steppedProgression = 1..10 step 3
    val sameSteppedProgression = 1..10 step 3
    val steppedLongProgression = 1L..10L step 3
    val sameSteppedLongProgression = 1L..10L step 3
    val steppedCharProgression = 'a'..'f' step 2
    val sameSteppedCharProgression = 'a'..'f' step 2
    val longUntil = 4294967297L until 4294967300L
    val sameLongUntil = 4294967297L until 4294967300L
    val longDownTo = 4294967299L downTo 4294967297L
    val sameLongDownTo = 4294967299L downTo 4294967297L
    val charUntil = 'a' until 'c'
    val sameCharUntil = 'a' until 'c'
    val charDownTo = 'c' downTo 'a'
    val sameCharDownTo = 'c' downTo 'a'
    val longRange = 1L..3L
    val charRange = 'a'..'c'

    println(intRange == sameIntRange)
    println(intRange == differentIntRange)
    println(emptyIntRange == otherEmptyIntRange)
    println(steppedProgression == sameSteppedProgression)
    println(steppedLongProgression == sameSteppedLongProgression)
    println(steppedCharProgression == sameSteppedCharProgression)
    println(longUntil == sameLongUntil)
    println(longDownTo == sameLongDownTo)
    println(charUntil == sameCharUntil)
    println(charDownTo == sameCharDownTo)
    println(longRange == (1L..3L))
    println(charRange == ('a'..'c'))

    println(intRange.hashCode())
    println(emptyIntRange.hashCode())
    println(steppedProgression.hashCode())
    println(steppedLongProgression.hashCode())
    println(steppedCharProgression.hashCode())
    println(longUntil.hashCode())
    println(longDownTo.hashCode())
    println(charUntil.hashCode())
    println(charDownTo.hashCode())
    println(longRange.hashCode())
    println(charRange.hashCode())

    println(listOf(intRange).contains(sameIntRange))
    println(mapOf(intRange to "int")[sameIntRange])
    println(intRange.equals(sameIntRange))
    println(intRange.hashCode() == sameIntRange.hashCode())
}

private fun case_kuu_583_result_unit_hashcode() {
    val intResultHash: Int = Result.success(1).hashCode()
    val stringResultHash: Int = Result.success("abc").hashCode()
    val firstHash: Int = Result.success(1).hashCode()
    val secondHash: Int = Result.success(1).hashCode()
    val nullResultHash: Int = Result.success(null).hashCode()
    val exception = IllegalStateException("x")
    val failureHash: Int = Result.failure<Int>(exception).hashCode()

    println(intResultHash)
    println(stringResultHash)
    println(firstHash == secondHash)
    println(nullResultHash)
    println(failureHash == exception.hashCode())
}

// KUU-601: A reversed IntProgression must remain iterable in a for-loop.
private fun case_kuu_601_reversed_for_in() {
    for (i in (1..3).reversed()) print(i)
    println()

    val progression = (1..3).reversed()
    for (i in progression) print(i)
    println()

    val range: IntRange = 1..3
    for (i in range.reversed()) print(i)
    println()

    for (i in 3 downTo 1) print(i)
    println()

    println((1..3).reversed().count())
}

// KUU-753: Fully-qualified kotlin package references must resolve through
// class, object, and companion-member paths in expression position.
private fun case_kuu_753_fqn_kotlin_members() {
    println(kotlin.time.Duration.ZERO)
    println(kotlin.math.PI)
    // Pass the object through an existing API so this case stays focused on
    // FQN resolution rather than Charset.toString() formatting.
    println("hello".toByteArray(kotlin.text.Charsets.UTF_8).size)
}

private fun case_kuu_819_long_range_boundary_iteration() {
    // KUU-819: signed range iteration must terminate at the inclusive
    // endpoint instead of wrapping to the opposite boundary.

    // Singleton ranges on the boundary.
    println((Long.MAX_VALUE..Long.MAX_VALUE).toList())
    println((Long.MIN_VALUE..Long.MIN_VALUE).toList())
    println((Long.MAX_VALUE..Long.MAX_VALUE).count())

    // Multi-element progressions ending exactly on the boundary.
    println((Long.MAX_VALUE - 4L..Long.MAX_VALUE step 2L).toList())
    println((Long.MIN_VALUE + 4L downTo Long.MIN_VALUE step 2L).toList())

    // reversed() of a boundary-ending range.
    println((Long.MAX_VALUE - 2L..Long.MAX_VALUE).reversed().toList())

    // Explicit iterator stays exhausted after the endpoint.
    val it = (Long.MAX_VALUE - 1L..Long.MAX_VALUE).iterator()
    while (it.hasNext()) println(it.next())
    println(it.hasNext())

    // Keep the generic Iterable dispatch path working for a range value too.
    val iterableRange: Iterable<Long> = Long.MAX_VALUE..Long.MAX_VALUE
    val iterableIterator = iterableRange.iterator()
    println(iterableIterator.hasNext())
    println(iterableIterator.next())
    println(iterableIterator.hasNext())

    // for-in over a boundary-ending range.
    for (v in Long.MAX_VALUE - 2L..Long.MAX_VALUE) println(v)

    // contains on stepped progressions. NOTE: real kotlinc linear-scans `in`
    // on progressions, so spans are kept small enough to verify — the
    // full-span (>2^63 distance) variants are covered by unit tests and by
    // the ULong cases below.
    println(Int.MAX_VALUE in (Int.MIN_VALUE + 2..Int.MAX_VALUE))
    println(1 in (10 downTo 1 step 3))
    println(0 in (10 downTo 1 step 3))
    println(7 in (1..10 step 3))

    // take/drop/sum on boundary-ending IntRanges.
    println((Int.MAX_VALUE - 1..Int.MAX_VALUE).take(5))
    println((Int.MAX_VALUE - 1..Int.MAX_VALUE).drop(1))
    println((Int.MIN_VALUE..Int.MIN_VALUE).sum())

    // Int sums wrap at 32 bits (Int.MIN + (MIN+1) + (MIN+2) mod 2^32).
    println((Int.MIN_VALUE..Int.MIN_VALUE + 2).sum())

    // Descending ULong contains: the Kotlin-side path keeps ULong
    // comparisons exact; negative step must not sign-extend.
    println((9uL downTo 0uL step 3).contains(0uL))
    println((9uL downTo 0uL step 3).contains(4uL))
    println((9uL downTo 3uL step 3).contains(0uL))
}

// KUU-965: Package-qualified kotlin.comparisons.minOf/maxOf calls fold
// through the same inline lowering as the unqualified spelling instead of
// emitting a reference to the source-backed (never-linked) symbol.
private fun case_kuu_965_fqn_comparisons_minof() {
    println(kotlin.comparisons.minOf(2L, 3L))
    println(kotlin.comparisons.maxOf(2L, 3L))
    println(kotlin.comparisons.minOf(5, 1))
    println(kotlin.comparisons.maxOf(5, 1))
    println(kotlin.comparisons.minOf(2L, 3L, 1L))
    println(kotlin.comparisons.minOf(4L, 2L, 6L, 1L))
    println(kotlin.comparisons.minOf(2.5, 1.5))
    println(kotlin.comparisons.maxOf(2.5f, 1.5f))
    println(kotlin.comparisons.minOf("abc", "abd"))
    println(kotlin.comparisons.maxOf("abc", "abd"))
    println(kotlin.comparisons.minOf(3, 2, 1, comparator = kotlin.comparisons.naturalOrder<Int>()))
    println(kotlin.comparisons.maxOf(3, 2, 1, comparator = kotlin.comparisons.naturalOrder<Int>()))
}

private fun case_kuu_999_closed_floating_point_range_members() {
    val r = 0.0..1.0
    println(r.start)
    println(r.endInclusive)
    println(r.isEmpty())
    println(r.toString())
    println((1.0..0.0).isEmpty())

    val f = 0.0f..1.0f
    println(f.start)
    println(f.endInclusive)
    println(f.isEmpty())
    println(f.toString())
    println((1.0f..0.0f).isEmpty())

    val doubleRange: ClosedFloatingPointRange<Double> = -1.25..2.5
    val doubleStart: Double = doubleRange.start
    val doubleEnd: Double = doubleRange.endInclusive
    println(doubleStart)
    println(doubleEnd)
    println(doubleEnd - doubleStart)
    println(doubleRange.isEmpty())
    println(doubleRange.toString())
    val doubleAlias = doubleRange
    println(doubleAlias.start)
    println(doubleAlias.endInclusive)

    val floatRange: ClosedFloatingPointRange<Float> = -1.25f..2.5f
    val floatStart: Float = floatRange.start
    val floatEnd: Float = floatRange.endInclusive
    println(floatStart)
    println(floatEnd)
    println(floatEnd - floatStart)
    println(floatRange.isEmpty())
    println(floatRange.toString())
    val floatAlias = floatRange
    println(floatAlias.start)
    println(floatAlias.endInclusive)

    println((-2.5..-1.25).start)
    println((-2.5f..-1.25f).endInclusive)
    println((1.0..1.0).isEmpty())
    println((1.0f..1.0f).isEmpty())
    println((Double.NaN..1.0).start)
    println((0.0..Double.NaN).endInclusive)
    println((Double.NaN..1.0).isEmpty())
    println((0.0..Double.NaN).isEmpty())
    println((Float.NaN..1.0f).start)
    println((0.0f..Float.NaN).endInclusive)
    println((Float.NaN..1.0f).isEmpty())
    println((0.0f..Float.NaN).isEmpty())
    println((Double.NEGATIVE_INFINITY..Double.POSITIVE_INFINITY).start)
    println((Double.NEGATIVE_INFINITY..Double.POSITIVE_INFINITY).endInclusive)
    println((Float.NEGATIVE_INFINITY..Float.POSITIVE_INFINITY).start)
    println((Float.NEGATIVE_INFINITY..Float.POSITIVE_INFINITY).endInclusive)
    println((-0.0..0.0).start)
    println((-0.0f..0.0f).start)
    println((1..3).start)
    println((1L..3L).endInclusive)
}

private fun case_kuu_range_progression_step1_equality() {
    println(1..5 step 1); println((1..5).reversed().reversed()); println((1..3 step 1) == (1..3)); println((1..3) == (1..3 step 1))
    println((1L..3L step 1) == (1L..3L)); println(('a'..'c' step 1) == ('a'..'c')); println((1..3) == (1..3))
}

private fun case_kuu_range_until_empty_step() {
    val r = 5 until 3
    println(r); println(r.step); println((5 until 3 step 2).step); println(r.reversed()); println((5L until 3L).step); println(r.isEmpty())
}

private fun case_kuu_range_until_min_bound() {
    val r = 7 until Int.MIN_VALUE; println("${r.first} ${r.last} ${r.isEmpty()}")
    val u = 7u until 0u; println("${u.first} ${u.last} ${u.isEmpty()}")
    val l = 7L until Long.MIN_VALUE; println("${l.first} ${l.last}")
    val ul = 7uL until 0uL; println("${ul.first} ${ul.last} ${ul.isEmpty()}")
    val c = 'x' until '\u0000'; println("${c.first.code} ${c.last.code} ${c.isEmpty()}")
}

fun main() {
    println("=== kuu_3490_boolean_compareto ===")
    case_kuu_3490_boolean_compareto()
    println("=== kuu_3491_array_join_to_string ===")
    case_kuu_3491_array_join_to_string()
    println("=== kuu_3537_cloneable ===")
    case_kuu_3537_cloneable()
    println("=== kuu_3566_reflection_not_supported ===")
    case_kuu_3566_reflection_not_supported()
    println("=== kuu_3604_sumof_run_selector ===")
    case_kuu_3604_sumof_run_selector()
    println("=== kuu_3649_callref_primitive_arg ===")
    case_kuu_3649_callref_primitive_arg()
    println("=== kuu_3667_map_indexed_write_valid ===")
    case_kuu_3667_map_indexed_write_valid()
    println("=== kuu_3781_context_anonymous_fun_expr_body ===")
    case_kuu_3781_context_anonymous_fun_expr_body()
    println("=== kuu_3781_context_block_no_optin ===")
    case_kuu_3781_context_block_no_optin()
    println("=== kuu_3838_object_literal_function_type_supertype ===")
    case_kuu_3838_object_literal_function_type_supertype()
    println("=== kuu_3862_iterable_maxofornull_selector ===")
    case_kuu_3862_iterable_maxofornull_selector()
    println("=== kuu_3875_local_class_function_supertype ===")
    case_kuu_3875_local_class_function_supertype()
    println("=== kuu_3997_java_math_toradians ===")
    case_kuu_3997_java_math_toradians()
    println("=== kuu_4006_lambda_expr_body_anonymous_function ===")
    case_kuu_4006_lambda_expr_body_anonymous_function()
    println("=== kuu_4019_mutable_map_replace ===")
    case_kuu_4019_mutable_map_replace()
    println("=== kuu_4025_hexformat_scalar_variants ===")
    case_kuu_4025_hexformat_scalar_variants()
    println("=== kuu_4409_local_fun_where ===")
    case_kuu_4409_local_fun_where()
    println("=== kuu_565_implicit_mutable_list ===")
    case_kuu_565_implicit_mutable_list()
    println("=== kuu_575_range_value_semantics ===")
    case_kuu_575_range_value_semantics()
    println("=== kuu_583_result_unit_hashcode ===")
    case_kuu_583_result_unit_hashcode()
    println("=== kuu_601_reversed_for_in ===")
    case_kuu_601_reversed_for_in()
    println("=== kuu_753_fqn_kotlin_members ===")
    case_kuu_753_fqn_kotlin_members()
    println("=== kuu_819_long_range_boundary_iteration ===")
    case_kuu_819_long_range_boundary_iteration()
    println("=== kuu_965_fqn_comparisons_minof ===")
    case_kuu_965_fqn_comparisons_minof()
    println("=== kuu_999_closed_floating_point_range_members ===")
    case_kuu_999_closed_floating_point_range_members()
    println("=== kuu_range_progression_step1_equality ===")
    case_kuu_range_progression_step1_equality()
    println("=== kuu_range_until_empty_step ===")
    case_kuu_range_until_empty_step()
    println("=== kuu_range_until_min_bound ===")
    case_kuu_range_until_min_bound()
}
