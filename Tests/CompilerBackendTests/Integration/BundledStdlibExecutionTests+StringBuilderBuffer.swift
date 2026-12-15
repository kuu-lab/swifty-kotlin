import Testing

// StringBuilder is a pure-Kotlin stdlib class (CharArray buffer + count).
// These executed cases pin the behavior the removed Swift bridge
// (RuntimeStringBuilder.swift) used to provide; expected output is kotlinc/JVM.
extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testStringBuilderCapacityGrowthAndTrim(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            #"""
            fun main() {
                val sb = StringBuilder()
                println(sb.capacity())
                sb.append("a".repeat(20))
                println(sb.capacity())
                sb.clear()
                println(sb.capacity())
                val c = StringBuilder(2)
                c.append("ab")
                c.insert(1, c as CharSequence)
                println(c)
                println(c.capacity())
                c.ensureCapacity(100)
                println(c.capacity())
                c.ensureCapacity(10)
                println(c.capacity())
                c.trimToSize()
                println(c.capacity())
                println(StringBuilder("abc").capacity())
                println(StringBuilder(StringBuilder("abc") as CharSequence).capacity())
                try { StringBuilder(-1) } catch (e: NegativeArraySizeException) { println("neg ${e.message}") }
            }
            """#,
            expectedOutput: "16\n34\n34\naabb\n6\n100\n100\n4\n19\n19\nneg -1\n",
            moduleName: "StringBuilderCapacityGrowth",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func testStringBuilderEditingOperations(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            #"""
            fun main() {
                val sb = StringBuilder("hello")
                sb.append(' ').append(42).append(true).append(null as String?)
                println(sb)
                println(sb.indexOf("l"))
                println(sb.indexOf("l", 3))
                println(sb.lastIndexOf("l"))
                println(sb.lastIndexOf("l", 2))
                println(sb.indexOf(""))
                println(sb.lastIndexOf(""))
                println(sb.indexOf("zz"))
                println(sb.substring(1, 4))
                println(sb.substring(6))
                sb.insert(0, "[").insert(sb.length, ']').insert(1, 99).insert(1, null as String?)
                println(sb)
                sb.setLength(5)
                println(sb)
                sb.setLength(7)
                println(sb.toString().map { it.code })
                println(StringBuilder("hello").delete(1, 3))
                println(StringBuilder("hello").delete(3, 99))
                println(StringBuilder("hello").deleteCharAt(0))
                println(StringBuilder("hello").replace(1, 3, "EEEE"))
                println(StringBuilder("hello").replace(1, 4, ""))
                val s = StringBuilder("hello")
                s[0] = 'J'
                s.setCharAt(4, 'y')
                println(s)
                println(StringBuilder("0123").insert(2, charArrayOf('a', 'b')))
                println(StringBuilder("0123").insertRange(1, charArrayOf('a', 'b', 'c'), 1, 3))
                println(StringBuilder("0123").insertRange(4, "wxyz", 2, 4))
                println(StringBuilder().append(charArrayOf('p', 'q', 'r')).append(charArrayOf('s', 't', 'u'), 1, 2))
                val chars = CharArray(6) { '.' }
                StringBuilder("wxyz").toCharArray(chars, 1, 1, 3)
                println(chars.concatToString())
                val self = StringBuilder("ab")
                self.append(self)
                println(self)
            }
            """#,
            expectedOutput: """
            hello 42truenull
            2
            3
            15
            2
            0
            16
            -1
            ell
            42truenull
            [null99hello 42truenull]
            [null
            [91, 110, 117, 108, 108, 0, 0]
            hlo
            hel
            ello
            hEEEElo
            ho
            Jelly
            01ab23
            0bc123
            0123yz
            pqrtu
            .xy...
            abab

            """,
            moduleName: "StringBuilderEditingOperations",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func testStringBuilderSurrogatesAndBoundsErrors(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            #"""
            fun main() {
                val surr = StringBuilder()
                surr.appendCodePoint(0x1F600)
                surr.append('\uD800')
                println(surr.length)
                println(surr.toString().map { it.code })
                println(surr.reverse().toString().map { it.code })
                println(surr.substring(1).map { it.code })
                try { StringBuilder("ab")[5] } catch (e: IndexOutOfBoundsException) { println("get ${e.message}") }
                try { StringBuilder("ab").insert(5, "x") } catch (e: IndexOutOfBoundsException) { println("ins ${e.message}") }
                try { StringBuilder("ab").substring(1, 5) } catch (e: IndexOutOfBoundsException) { println("sub ${e.message}") }
                try { StringBuilder("ab").setLength(-1) } catch (e: IndexOutOfBoundsException) { println("len ${e.message}") }
                try { StringBuilder("ab").toCharArray(CharArray(1), 0, 0, 2) } catch (e: IndexOutOfBoundsException) { println("tca ${e.message}") }
            }
            """#,
            expectedOutput: """
            3
            [55357, 56832, 55296]
            [55296, 55357, 56832]
            [55357, 56832]
            get Index 5 out of bounds for length 2
            ins Range [5, 2) out of bounds for length 2
            sub Range [1, 5) out of bounds for length 2
            len String index out of range: -1
            tca Range [0, 2) out of bounds for length 1

            """,
            moduleName: "StringBuilderSurrogatesAndBounds",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    // The builder is an ordinary Kotlin object: interface dispatch, runtime
    // rendering (println, templates, collections, data-class toString) and
    // CharSequence consumers in the runtime must all reach the Kotlin members.
    @Test(arguments: [true, false])
    func testStringBuilderInteropWithRuntimeAndInterfaces(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            #"""
            import java.io.StringWriter

            data class Holder(val name: String, val sb: StringBuilder)

            fun describe(cs: CharSequence): String = "len=${cs.length} first=${cs[0]} sub=${cs.subSequence(1, 3)}"

            fun appendVia(a: Appendable) {
                a.append("x")
                a.append('y')
                a.append("abcdef", 1, 3)
            }

            fun main() {
                val sb = StringBuilder("hi")
                appendVia(sb)
                println(sb)
                println("<$sb>")
                println(describe(sb))
                println(sb is CharSequence)
                println((sb as Any) is Appendable)
                println(StringBuilder("abc").compareTo(StringBuilder("abd")))
                println(StringBuilder("abc") < StringBuilder("abcd"))
                println(Holder("n", StringBuilder("v")))
                println(listOf(StringBuilder("a"), StringBuilder("b")))
                println("abc".contentEquals(StringBuilder("abc")))
                println("xabcx".contains(StringBuilder("abc")))
                println(buildString { append("bs"); append(1); appendLine(); append("end") })
                println(buildString(4) { repeat(10) { append(it) } })
                println(String(charArrayOf('c', 'h')))
                val sw = StringWriter()
                sw.write("sw1")
                sw.append('!')
                println(sw.toString())
                println(sw.getBuffer())
            }
            """#,
            expectedOutput: """
            hixybc
            <hixybc>
            len=6 first=h sub=ix
            true
            true
            -1
            true
            Holder(name=n, sb=v)
            [a, b]
            true
            true
            bs1
            end
            0123456789
            ch
            sw1!
            sw1!

            """,
            moduleName: "StringBuilderRuntimeInterop",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
