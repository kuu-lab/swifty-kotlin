import Testing

// StringBuilder is a pure-Kotlin stdlib class (CharArray buffer + count).
// These executed cases pin the behavior the removed Swift bridge
// (RuntimeStringBuilder.swift) used to provide; expected output is kotlinc/JVM.
extension BundledStdlibExecutionTests {
    @Test
    func testStringBuilderCapacityGrowthAndTrim() throws {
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
            allowDefaultStdlibLibrary: true
        )
    }

}
