import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCallByAcceptsArraysAllocatedByToTypedArray() throws {
        try assertKotlinOutput(
            """
            fun sourceWords(vararg words: String): Array<out String> = words

            fun main() {
                val reference = ::sourceWords
                val parameter = reference.parameters[0]
                val emptyArray = emptyList<String>().toTypedArray()
                val populatedArray = listOf("typed").toTypedArray()
                println("empty:" + reference.callBy(mapOf(parameter to emptyArray)).size)
                println("populated:" + reference.callBy(mapOf(parameter to populatedArray)).joinToString())
            }
            """,
            moduleName: "CallByToTypedArrayComponentMetadata",
            expected: "empty:0\npopulated:typed\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testArrayIsArrayOfMatchesComponentAssignability() throws {
        try assertKotlinOutput(
            """
            inline fun <reified T : Any> checkReified(a: Array<*>): Boolean = a.isArrayOf<T>()

            fun viaWith(a: Array<*>): Boolean = with(a) { isArrayOf<Int>() }

            fun main() {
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
            """,
            moduleName: "ArrayIsArrayOfComponentCheck",
            expected: "true\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\nfalse\ntrue\nnull\ntrue\ntrue\ntrue\nfalse\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCovariantArrayViewRejectsMismatchedStores() throws {
        try assertKotlinOutput(
            """
            open class Animal(val name: String)
            class Dog(name: String) : Animal(name)
            interface Speaker { fun speak(): String }
            class Parrot : Speaker { override fun speak() = "squawk" }

            inline fun tryStore(label: String, block: () -> Unit) {
                try {
                    block()
                    println("$label: stored")
                } catch (e: Exception) {
                    println("$label: ${e::class.simpleName}")
                }
            }

            fun main() {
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
            """,
            moduleName: "ArrayStoreExceptionRegression",
            expected: """
            c1: ArrayStoreException
            c2: ArrayStoreException
            c3: ArrayStoreException
            7
            ok
            str 42
            9
            set: ArrayStoreException
            v true
            7 3.14
            numstr: ArrayStoreException
            d2
            parrot: ArrayStoreException
            squawk
            dogsp: ArrayStoreException
            z
            charint: ArrayStoreException
            9
            longdbl: ArrayStoreException
            longok: stored
            fill: ArrayStoreException
            1 2
            nested-ok-type: stored
            nested-bad: ArrayStoreException

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCollectionToStringCallsElementOverrides() throws {
        try compileAndRunKotlin(
            """
            class V(val x: Int) {
                override fun toString(): String = "V$x"
            }
            data class D(val x: Int)
            data class W(val l: List<D>, val v: V)
            fun main() {
                println(V(1))
                println(D(1))
                println(listOf(V(1), V(2)))
                println(listOf(D(1), D(2)))
                println(setOf(V(1)))
                println(mapOf("k" to V(1)))
                println(mapOf(V(1) to "k"))
                println(listOf(listOf(V(1))))
                println("${listOf(V(1))}")
                println(listOf(V(1)).joinToString())
                println(W(listOf(D(1)), V(2)))
                println(Pair(V(1), D(2)))
                println(listOf(Pair(V(1), 2)))
            }
            """,
            expectedOutput: """
            V1
            D(x=1)
            [V1, V2]
            [D(x=1), D(x=2)]
            [V1]
            {k=V1}
            {V1=k}
            [[V1]]
            [V1]
            V1
            W(l=[D(x=1)], v=V2)
            (V1, D(x=2))
            [(V1, 2)]

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testListSumOnNonIntElementTypesExecutesThroughBundledKotlin() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                println(listOf(1u, 2u, 3u).sum())
                println(listOf(1uL, 2uL, 3uL).sum())
                println(listOf(1L, 2L, 3L).sum())
                println(listOf(1.0, 2.0).sum())

                val emptyUInt: List<UInt> = listOf()
                println(emptyUInt.sum())

                val uintOverflow: List<UInt> = listOf(UInt.MAX_VALUE, 1u)
                println(uintOverflow.sum())
            }
            """,
            expectedOutput: """
            6
            6
            6
            3.0
            0
            0

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testListSumOfWithUnsignedSelectorExecutesThroughBundledKotlin() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val values = listOf(1, 2, 3)
                println(values.sumOf { it.toUInt() })
                println(values.sumOf { it.toULong() })
                println(emptyList<Int>().sumOf { it.toUInt() })
                println(listOf("a").sumOf { UInt.MAX_VALUE })
            }
            """,
            expectedOutput: """
            6
            6
            0
            4294967295

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testLocalFunctionVarargArrays() throws {
        try compileAndRunKotlin(
            """
            class T {
                fun f() {
                    fun va(vararg a: String): Array<out String> = a
                    println(va("x", "y").size)
                }
            }
            fun main() {
                T().f()
                fun va(vararg a: String): Array<out String> = a
                println(va("x", "y").size)
            }
            """,
            expectedOutput: "2\n2\n",
            moduleName: "KUU1684LocalFunctionVarargArrays"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSequenceMapIndexedAndWithIndexSourceHasNextCount() throws {
        try compileAndRunKotlin(
            """
            class CS<out T>(private val s: Sequence<T>) : Sequence<T> {
                var c = 0
                inner class I(private val it: Iterator<T>) : Iterator<T> {
                    override fun hasNext() = it.hasNext().also { c++ }
                    override fun next() = it.next()
                }
                override fun iterator() = I(s.iterator())
            }
            fun main() {
                val xs = CS(listOf("a","b").asSequence())
                for ([i, x] in xs.withIndex()) { }
                println("withIndex=${xs.c}")
                val ys = CS(listOf("a","b","c","d").asSequence())
                for (e in ys.mapIndexed { index, value -> value }) { }
                println("mapIndexed=${ys.c}")
                println(CS(listOf("a").asSequence()).withIndex().toList())
            }
            """,
            expectedOutput: "withIndex=3\nmapIndexed=5\n[IndexedValue(index=0, value=a)]\n",
            moduleName: "KUU3809SequenceMapIndexedHasNext"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testSourceBackedOpenRangeInterfaceDispatch() throws {
        try compileAndRunKotlin(
            """
            class CustomOpenRange : OpenEndRange<Float> {
                override val start: Float get() = 7.0f
                override val endExclusive: Float get() = 9.0f
                override fun contains(value: Float): Boolean = value == 42.0f
                override fun isEmpty(): Boolean = true
            }

            class CustomClosedRange : ClosedRange<Int> {
                override val start: Int get() = 1
                override val endInclusive: Int get() = 9
                override fun isEmpty(): Boolean = true
            }

            fun main() {
                val floatOpen = 1.25f..<3.75f
                println(floatOpen.start)
                println(floatOpen.endExclusive)
                println(1.25f in floatOpen)
                println(floatOpen.contains(3.75f))
                println(floatOpen.isEmpty())

                val doubleOpen = 2.5..<5.5
                println(doubleOpen.start)
                println(doubleOpen.endExclusive)
                println(doubleOpen.contains(4.0f))
                println(5.5 in doubleOpen)

                val custom = CustomOpenRange()
                println(custom.start)
                println(custom.endExclusive)
                println(42.0f in custom)
                println(custom.contains(8.0f))

                val nullable: OpenEndRange<Float>? = custom
                println(nullable?.endExclusive)
                val absent: OpenEndRange<Float>? = null
                println(absent?.endExclusive)

                val star: ClosedRange<*> = CustomClosedRange()
                println(star.isEmpty())
            }
            """,
            expectedOutput: """
            1.25
            3.75
            true
            false
            false
            2.5
            5.5
            true
            false
            7.0
            9.0
            true
            false
            9.0
            null
            true

            """,
            moduleName: "SourceBackedOpenRangeInterfaceDispatch",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testFloatingPointRangesMembershipAndStringification() throws {
        try compileAndRunKotlin(
            """
            fun main() {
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
            """,
            expectedOutput: """
            true
            true
            true
            false
            true
            true
            1.0
            10.5
            true
            true
            false
            1.0..10.5
            1.0..10.5
            true
            true
            1.0
            10.5
            true
            true
            false
            1.0..10.5
            1.0..10.5
            true
            true
            true
            true
            true
            false
            false
            false
            1.0..<10.5
            1.0..<10.5
            true
            false
            false
            false
            1.0..<10.5
            1.0..<10.5

            """,
            moduleName: "FloatingPointRanges"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testGenericFloatingPointComparisonsUseIEEE() throws {
        try compileAndRunKotlin(
            """
            fun <T : Double> genericDoubleEqual(a: T, b: T): Boolean = a == b
            fun <T : Double> genericDoubleNotEqual(a: T, b: T): Boolean = a != b
            fun <T : Double> genericDoubleLess(a: T, b: T): Boolean = a < b
            fun <T : Double> genericDoubleLessOrEqual(a: T, b: T): Boolean = a <= b
            fun <T : Double> genericDoubleGreater(a: T, b: T): Boolean = a > b
            fun <T : Double> genericDoubleGreaterOrEqual(a: T, b: T): Boolean = a >= b
            fun <T : Float> genericFloatEqual(a: T, b: T): Boolean = a == b
            fun <T : Float> genericFloatNotEqual(a: T, b: T): Boolean = a != b
            fun <T : Float> genericFloatLess(a: T, b: T): Boolean = a < b
            fun <T : Float> genericFloatLessOrEqual(a: T, b: T): Boolean = a <= b
            fun <T : Float> genericFloatGreater(a: T, b: T): Boolean = a > b
            fun <T : Float> genericFloatGreaterOrEqual(a: T, b: T): Boolean = a >= b
            fun <T : Double?> genericNullableBoundEqual(a: T, b: T): Boolean = a == b
            fun <A : Double, B : Double?> genericNullableEqual(a: A, b: B): Boolean = a == b

            fun castDoubleEqual(a: Any, b: Any): Boolean = (a as Double) == (b as Double)
            fun castDoubleNotEqual(a: Any, b: Any): Boolean = (a as Double) != (b as Double)
            fun castDoubleLess(a: Any, b: Any): Boolean = (a as Double) < (b as Double)
            fun castNullableDoubleEqual(a: Any?, b: Any?): Boolean = (a as Double?) == (b as Double?)
            fun smartCastDoubleLess(a: Any?, b: Any?): Boolean =
                if (a is Double && b is Double) a < b else false
            fun smartCastNullableDoubleEqual(a: Any?, b: Any?): Boolean =
                if (a is Double? && b is Double?) a == b else false
            fun smartCastNullableDoubleNotEqual(a: Any?, b: Any?): Boolean =
                if (a is Double? && b is Double?) a != b else false
            fun smartCastMixedNullableDoubleEqual(a: Any?, b: Any?): Boolean =
                if (a is Double && b is Double?) a == b else false
            fun smartCastMixedNullableDoubleNotEqual(a: Any?, b: Any?): Boolean =
                if (a is Double && b is Double?) a != b else false

            fun main() {
                println(castDoubleEqual(-0.0, 0.0))
                println(castDoubleNotEqual(-0.0, 0.0))
                println(castDoubleLess(-0.0, 0.0))
                println(castNullableDoubleEqual(-0.0, 0.0))
                println(smartCastDoubleLess(-0.0, 0.0))
                println(smartCastNullableDoubleEqual(-0.0, 0.0))
                println(smartCastNullableDoubleNotEqual(-0.0, 0.0))
                println(smartCastNullableDoubleEqual(Double.NaN, Double.NaN))
                println(smartCastNullableDoubleNotEqual(Double.NaN, Double.NaN))
                println(smartCastNullableDoubleEqual(null, null))
                println(smartCastNullableDoubleEqual(null, 0.0))
                println(smartCastMixedNullableDoubleEqual(-0.0, 0.0))
                println(smartCastMixedNullableDoubleNotEqual(-0.0, 0.0))
                println(smartCastMixedNullableDoubleEqual(-0.0, null))
                println(smartCastMixedNullableDoubleNotEqual(-0.0, null))
                println(genericDoubleEqual(-0.0, 0.0))
                println(genericDoubleNotEqual(-0.0, 0.0))
                println(genericDoubleLess(-0.0, 0.0))
                println(genericDoubleLessOrEqual(-0.0, 0.0))
                println(genericDoubleGreater(-0.0, 0.0))
                println(genericDoubleGreaterOrEqual(-0.0, 0.0))
                println(genericDoubleEqual(Double.NaN, Double.NaN))
                println(genericDoubleNotEqual(Double.NaN, Double.NaN))
                println(genericDoubleLess(Double.NaN, 0.0))
                println(genericDoubleLessOrEqual(Double.NaN, 0.0))
                println(genericDoubleGreater(Double.NaN, 0.0))
                println(genericDoubleGreaterOrEqual(Double.NaN, 0.0))
                println(genericFloatEqual(-0.0f, 0.0f))
                println(genericFloatNotEqual(-0.0f, 0.0f))
                println(genericFloatLess(-0.0f, 0.0f))
                println(genericFloatLessOrEqual(-0.0f, 0.0f))
                println(genericFloatGreater(-0.0f, 0.0f))
                println(genericFloatGreaterOrEqual(-0.0f, 0.0f))
                println(genericFloatEqual(Float.NaN, Float.NaN))
                println(genericFloatNotEqual(Float.NaN, Float.NaN))
                println(genericFloatLess(Float.NaN, 0.0f))
                println(genericFloatLessOrEqual(Float.NaN, 0.0f))
                println(genericFloatGreater(Float.NaN, 0.0f))
                println(genericFloatGreaterOrEqual(Float.NaN, 0.0f))
                println(genericNullableBoundEqual(-0.0, 0.0))
                println(genericNullableBoundEqual(null, null))
                println(genericNullableEqual(-0.0, 0.0))
                println(genericNullableEqual(0.0, null))
                println(genericNullableEqual(Double.NaN, Double.NaN))
            }
            """,
            expectedOutput: "true\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\nfalse\nfalse\n",
            moduleName: "KUU3508IEEEComparisons",
            allowDefaultStdlibLibrary: true,
            requireNoCompilerDiagnostics: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testMemberFieldCompoundAssignConvertsPrimitiveAndClassRHS() throws {
        try compileAndRunKotlin(
            """
            class Foo(val x: Int) {
                override fun toString(): String = "Foo(" + x + ")"
            }
            class Holder(var s: String)
            fun main() {
                val h = Holder("start=")
                h.s += Foo(1)
                println(h.s)

                val h2 = Holder("n=")
                h2.s += 42
                println(h2.s)

                val h3 = Holder("b=")
                h3.s += true
                println(h3.s)

                val h4 = Holder("nullable=")
                val nf: Foo? = null
                h4.s += nf
                println(h4.s)
            }
            """,
            expectedOutput: "start=Foo(1)\nn=42\nb=true\nnullable=null\n"
        )
    }

    @Test
    func testIndexedStringCompoundAssignConvertsArbitraryRHS() throws {
        try compileAndRunKotlin(
            """
            class Item { override fun toString(): String = "item" }
            class NullableHolder(var text: String?)
            fun fromBody(): String { do { return "body" } while ("${throw IllegalStateException("bad")}" == "x") }
            fun main() {
                val strings = arrayOf("a")
                strings[0] += 2; strings[0] += true; strings[0] += Item()
                println(strings[0])
                val nullable = arrayOf<String?>(null)
                nullable[0] += 3; println(nullable[0])
                val list = mutableListOf("l"); list[0] += false; println(list[0])
                val map = mutableMapOf(1 to "m"); map[1] += 4; map[2] += 5
                println(map[1]); println(map[2]); println(fromBody())
                var text: String? = null; text += 42
                val normalized: String = text; println(normalized)
                val holder = NullableHolder(null); holder.text += true; println(holder.text)
            }
            """,
            expectedOutput: "a2trueitem\nnull3\nlfalse\nm4\nnull5\nbody\nnull42\nnulltrue\n"
        )
    }

}

extension BundledStdlibExecutionTests {
    @Test
    func testNullableStringPlusAndCompoundAssignRenderNullLiteral() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                var local: String? = null
                local += 42
                println(local)

                val nullableLeft: String? = null
                println(nullableLeft + 42)

                val nullableRight: String? = null
                println("prefix" + nullableRight)
            }
            """,
            expectedOutput: "null42\nnull42\nprefixnull\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func testImmutableBlobFactoryLinksAndTruncatesVarargs() throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("DEPRECATION_ERROR")

            import kotlin.native.immutableBlobOf

            fun main() {
                val direct = immutableBlobOf(0x41, 0x42)
                println(direct.size)
                println(direct[0])
                val source = shortArrayOf(65, 255, 256, -1)
                val blob = immutableBlobOf(*source)
                println(blob.size)
                println(blob[0])
                println(blob[1])
                println(blob[2])
                println(blob[3])
                val empty = immutableBlobOf()
                println(empty.size)
            }
            """,
            expectedOutput: "2\n65\n4\n65\n-1\n0\n-1\n0\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func testByteStringCoreAndBuilderExecute() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.io.bytestring.ByteString
            import kotlinx.io.bytestring.ByteStringBuilder
            import kotlinx.io.bytestring.append
            import kotlinx.io.bytestring.encodeToByteString
            import kotlinx.io.bytestring.decodeToString
            import kotlinx.io.bytestring.indexOf
            import kotlinx.io.bytestring.lastIndexOf
            import kotlinx.io.bytestring.startsWith
            import kotlinx.io.bytestring.endsWith
            import kotlinx.io.bytestring.buildByteString
            import kotlinx.io.bytestring.unsafe.UnsafeByteStringApi
            import kotlinx.io.bytestring.unsafe.UnsafeByteStringOperations

            @OptIn(UnsafeByteStringApi::class)
            fun checkUnsafeSharing() {
                val array = byteArrayOf(66)
                val wrapped = UnsafeByteStringOperations.wrapUnsafe(array)
                array[0] = 67
                println(wrapped[0])
            }

            fun main() {
                val input = byteArrayOf(65, 66, 67)
                val bytes = ByteString(input)
                input[0] = 90
                println(bytes[0])
                val output = bytes.toByteArray()
                output[1] = 90
                println(bytes[1])
                println(bytes.substring(1).decodeToString())
                println(bytes.indexOf(66.toByte()))
                println(bytes.lastIndexOf(67.toByte()))
                println(bytes.startsWith(byteArrayOf(65, 66)))
                println(bytes.endsWith(ByteString(byteArrayOf(66, 67))))
                println(bytes == ByteString(byteArrayOf(65, 66, 67)))
                println(bytes.compareTo(ByteString(byteArrayOf(65, 66, 68))) < 0)
                println(bytes)
                // Vararg `Byte` arguments are boxed in this compiler, so raw-byte
                // operations on arrays built from them misread; exercise the
                // ByteArray factory instead (KUU vararg follow-up).
                println(ByteString(byteArrayOf(65, 66)).decodeToString())
                val unsigned = ByteString(0u.toUByte(), 255u.toUByte())
                println(unsigned[1])
                println(unsigned.toString())
                val builder = ByteStringBuilder(2)
                builder.append(65.toByte())
                builder.append(byteArrayOf(66, 67))
                builder.append(ByteString(byteArrayOf(68)))
                val built = builder.toByteString()
                builder.append(byteArrayOf(69, 70), 1)
                println(built.decodeToString())
                println("é".encodeToByteString().decodeToString())
                println(buildByteString { append(69.toByte()) }.decodeToString())
                checkUnsafeSharing()
            }
            """,
            expectedOutput: "65\n66\nBC\n1\n2\ntrue\ntrue\ntrue\ntrue\nByteString(size=3 hex=414243)\nAB\n-1\nByteString(size=2 hex=00ff)\nABCD\né\nE\n67\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func testByteStringHexAndBase64CodecExecute() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.io.bytestring.ByteString
            import kotlinx.io.bytestring.hexToByteString
            import kotlinx.io.bytestring.toHexString
            import kotlinx.io.bytestring.decode
            import kotlinx.io.bytestring.decodeIntoByteArray
            import kotlinx.io.bytestring.decodeToByteString
            import kotlinx.io.bytestring.decodeToString
            import kotlinx.io.bytestring.encode
            import kotlinx.io.bytestring.encodeIntoByteArray
            import kotlinx.io.bytestring.encodeToAppendable
            import kotlinx.io.bytestring.encodeToByteArray
            import kotlin.io.encoding.Base64
            import kotlin.io.encoding.ExperimentalEncodingApi
            import kotlin.text.HexFormat

            @OptIn(ExperimentalEncodingApi::class, ExperimentalStdlibApi::class)
            fun main() {
                val hexValue = ByteString(byteArrayOf(-85, 18, -51, -17))
                println(hexValue.toHexString())
                println(hexValue.toHexString(HexFormat.UpperCase))
                println(hexValue.toHexString(1, 3))
                println("ab12".hexToByteString().toHexString())
                try {
                    "xz".hexToByteString()
                } catch (e: IllegalArgumentException) {
                    println("hexToByteString-invalid")
                }

                val value = ByteString("Hello".encodeToByteArray())
                println(Base64.encode(value))
                println(Base64.encodeToByteArray(value).decodeToString())
                val dest = ByteArray(16)
                val written = Base64.encodeIntoByteArray(value, dest, 0)
                println("$written:${dest.decodeToString(0, written)}")
                val sb = StringBuilder()
                Base64.encodeToAppendable(value, sb)
                println(sb.toString())
                val encoded = ByteString("SGVsbG8=".encodeToByteArray())
                println(Base64.decode(encoded).decodeToString())
                println(Base64.decodeToByteString("SGVsbG8=").decodeToString())
                println(Base64.decodeToByteString(encoded).decodeToString())
                val out = ByteArray(8)
                val count = Base64.decodeIntoByteArray(encoded, out, 0)
                println("$count:${out.decodeToString(0, count)}")
                println(Base64.UrlSafe.encode(ByteString(byteArrayOf(62, 62, 62))))
                println(Base64.UrlSafe.decodeToByteString("Pj4-").decodeToString())

                // Same-named member calls must keep resolving while the
                // ByteString extensions are imported.
                println(Base64.encode("Hi".encodeToByteArray()))
                println(Base64.decode("SGk=").decodeToString())
            }
            """,
            expectedOutput: "ab12cdef\nAB12CDEF\n12cd\nab12\nhexToByteString-invalid\nSGVsbG8=\nSGVsbG8=\n8:SGVsbG8=\nSGVsbG8=\nHello\nHello\nHello\n5:Hello\nPj4-\n>>>\nSGk=\nHi\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestIsEqualComparisonContract() throws {
        try compileAndRunKotlin(
            """
            import java.security.MessageDigest

            fun main() {
                val digest = MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())
                val copy = digest.copyOf()
                val differentFirst = digest.copyOf()
                differentFirst[0] = (differentFirst[0] + 1).toByte()
                val differentLast = digest.copyOf()
                differentLast[15] = (differentLast[15] + 1).toByte()
                val shorter = digest.copyOfRange(0, 15)
                val longer = digest + byteArrayOf(0)

                println(MessageDigest.isEqual(digest, copy))
                println(MessageDigest.isEqual(digest, digest))
                println(MessageDigest.isEqual(digest, differentFirst))
                println(MessageDigest.isEqual(digest, differentLast))
                println(MessageDigest.isEqual(digest, shorter))
                println(MessageDigest.isEqual(digest, longer))
                println(MessageDigest.isEqual(null, null))
                println(MessageDigest.isEqual(digest, null))
                println(MessageDigest.isEqual(null, digest))
                println(MessageDigest.isEqual(ByteArray(0), ByteArray(0)))
            }
            """,
            expectedOutput: """
            true
            true
            false
            false
            false
            false
            true
            false
            false
            true

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestSha1Contract() throws {
        try compileAndRunKotlin(
            """
            import java.security.MessageDigest
            import java.security.NoSuchAlgorithmException

            fun hex(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

            fun main() {
                val md = MessageDigest.getInstance("SHA-1")
                println(md.algorithm)
                println(md.digestLength)
                println(hex(md.digest("abc".encodeToByteArray())))
                println(hex(MessageDigest.getInstance("SHA-1").digest()))

                val incremental = MessageDigest.getInstance("SHA-1")
                incremental.update("a".encodeToByteArray())
                incremental.update('b'.code.toByte())
                incremental.update("c".encodeToByteArray())
                println(hex(incremental.digest()))
                println(hex(incremental.digest()))

                // JDK digest(data) appends to buffered input rather than resetting.
                incremental.update("zzz".encodeToByteArray())
                println(hex(incremental.digest("abc".encodeToByteArray())))

                val multiBlock = ByteArray(200) { (it % 256).toByte() }
                println(hex(MessageDigest.getInstance("SHA-1").digest(multiBlock)))

                // Inputs straddling the 56-byte padding boundary and the
                // 64-byte block edge.
                for (size in listOf(55, 56, 64, 65)) {
                    val boundary = ByteArray(size) { (it * 7 + 3).toByte() }
                    println(hex(MessageDigest.getInstance("SHA-1").digest(boundary)))
                }

                val output = ByteArray(30)
                val written = MessageDigest.getInstance("SHA-1").digest(output, 4, 20)
                println(written)
                println(hex(output))

                println(MessageDigest.getInstance("sha-1").digestLength)
                println(hex(MessageDigest.getInstance("SHA1").digest("abc".encodeToByteArray())))
                println(hex(MessageDigest.getInstance("SHA").digest("abc".encodeToByteArray())))

                val sliced = MessageDigest.getInstance("SHA-1")
                val wrapped = "xxabcxx".encodeToByteArray()
                sliced.update(wrapped, 2, 3)
                println(hex(sliced.digest()))

                println(hex(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
                println(MessageDigest.getInstance("MD5").digestLength)
                println(hex(MessageDigest.getInstance("SHA-256").digest("abc".encodeToByteArray())))

                try {
                    MessageDigest.getInstance("FOO")
                } catch (e: NoSuchAlgorithmException) {
                    println(e.message)
                }
            }
            """,
            expectedOutput: """
            SHA-1
            20
            a9993e364706816aba3e25717850c26c9cd0d89d
            da39a3ee5e6b4b0d3255bfef95601890afd80709
            a9993e364706816aba3e25717850c26c9cd0d89d
            da39a3ee5e6b4b0d3255bfef95601890afd80709
            6328939a39d974a2e5286e331720ce0617dc3292
            54d11e99127d159799dbce10f51a75e697780478
            ddf57317ef34bfee3b6df83d359098930eb278bc
            a0d492bb0fc889d0eca3bc137066ab6f4f74f369
            bede92be29c3874e1b54ddc77988d606fc857a8e
            b05a80522b053d6dc7e0a517d0e70212c7dad11f
            20
            00000000da39a3ee5e6b4b0d3255bfef95601890afd80709000000000000
            20
            a9993e364706816aba3e25717850c26c9cd0d89d
            a9993e364706816aba3e25717850c26c9cd0d89d
            a9993e364706816aba3e25717850c26c9cd0d89d
            098f6bcd4621d373cade4e832627b4f6
            16
            ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            FOO MessageDigest not available

            """
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testMessageDigestSha256Contract() throws {
        try compileAndRunKotlin(
            """
            import java.security.MessageDigest
            import java.security.NoSuchAlgorithmException

            fun hex(bytes: ByteArray): String = bytes.joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

            fun main() {
                val md = MessageDigest.getInstance("SHA-256")
                println(md.algorithm)
                println(md.digestLength)
                println(hex(md.digest("abc".encodeToByteArray())))
                println(hex(MessageDigest.getInstance("SHA-256").digest()))

                val incremental = MessageDigest.getInstance("SHA-256")
                incremental.update("a".encodeToByteArray())
                incremental.update('b'.code.toByte())
                incremental.update("c".encodeToByteArray())
                println(hex(incremental.digest()))
                println(hex(incremental.digest()))

                // JDK digest(data) appends to buffered input rather than resetting.
                incremental.update("zzz".encodeToByteArray())
                println(hex(incremental.digest("abc".encodeToByteArray())))

                val multiBlock = ByteArray(200) { (it % 256).toByte() }
                println(hex(MessageDigest.getInstance("SHA-256").digest(multiBlock)))

                val output = ByteArray(40)
                val written = MessageDigest.getInstance("SHA-256").digest(output, 4, 32)
                println(written)
                println(hex(output))

                println(MessageDigest.getInstance("sha-256").digestLength)
                println(hex(MessageDigest.getInstance("SHA256").digest("abc".encodeToByteArray())))

                println(hex(MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())))
                println(MessageDigest.getInstance("MD5").digestLength)

                try {
                    MessageDigest.getInstance("FOO")
                } catch (e: NoSuchAlgorithmException) {
                    println(e.message)
                }
            }
            """,
            expectedOutput: """
            SHA-256
            32
            ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
            ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
            f57c1b3650d8f46bdd8c17c733844c0cc0e25d04060b9629c109ec7bd09c0224
            1901da1c9f699b48f6b2636e65cbf73abf99d0441ef67f5c540a42f7051dec6f
            32
            00000000e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b85500000000
            32
            ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
            098f6bcd4621d373cade4e832627b4f6
            16
            FOO MessageDigest not available

            """
        )
    }
}
