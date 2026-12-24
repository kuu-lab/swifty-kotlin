import Testing

extension BundledStdlibExecutionTests {
    /// JVM's `checkNotNull` throws on `v!!` for a *direct* flat `Int?`
    /// payload of `V(null)` — a carrier artifact (it cannot distinguish a
    /// null payload from a null object). KSwiftK deliberately treats `!!` on
    /// a statically non-null operand as a no-op instead (the ticket's "误
    /// throw"), so a few lines below intentionally diverge from JVM output.
    @Test
    func testNullAssertOnUnboxedNonNullOperandDoesNotProbePayload() throws {
        try compileAndRunKotlin(
            """
            @JvmInline
            value class IC(val s: Int?)

            @JvmInline
            value class VL(val s: Long)

            fun mkIC(): IC = IC(null)
            fun mkVL(): VL = VL(Long.MIN_VALUE)

            fun main() {
                // A non-null `V` slot's flat payload may legitimately hold the
                // sentinel bit pattern — `V(null)` here — and `!!` must not
                // throw on it. (JVM's checkNotNull NPEs on this direct flat
                // payload; the ticket declares that throw a bug, so KSwiftK
                // intentionally diverges.)
                val ic: IC = mkIC()
                println(ic!!.s == null)
                println(mkIC()!!.s == null)

                // A flat Long payload can itself collide with the sentinel
                // bit pattern (Int64.min) — `VL(Long.MIN_VALUE)!!` is a valid
                // non-null value on JVM and must not throw.
                val vl: VL = mkVL()
                println(vl!!.s == Long.MIN_VALUE)
                println(mkVL()!!.s)

                // Raw non-null primitives are unboxed too: `Long.MIN_VALUE!!`
                // is a legitimate Long, not null.
                val l: Long = Long.MIN_VALUE
                println(l!! == Long.MIN_VALUE)
                val u: ULong = 9223372036854775808UL
                println(u!! == 9223372036854775808UL)
                val d: Double = -0.0
                println(d!! == -0.0)

                // The `V?` slot still checks the nominal box: a non-null box
                // wrapping a null payload passes, a real null throws NPE.
                val n: IC? = IC(null)
                println(n!!.s == null)
                val z: IC? = null
                try {
                    z!!
                    println("z nothrow")
                } catch (e: NullPointerException) {
                    println("z npe")
                }

                // An unboxed value class delivered through a nullable box is
                // unwrapped before use; `!!` on the box is the same probe as
                // any nullable slot.
                fun takeNullable(v: IC?): IC = v!!
                println(takeNullable(IC(null)).s == null)
            }
            """,
            expectedOutput: """
            true
            true
            true
            -9223372036854775808
            true
            true
            true
            true
            z npe
            true

            """
        )
    }

}
