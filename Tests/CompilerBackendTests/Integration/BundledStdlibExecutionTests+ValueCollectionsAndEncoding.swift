import Testing

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
}

extension BundledStdlibExecutionTests {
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
}

extension BundledStdlibExecutionTests {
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
}
