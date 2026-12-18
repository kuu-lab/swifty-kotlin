import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func callingOtherMainAndReenteringEntryPreservesModuleState(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlinSources([
            """
            import kotlin.io.encoding.Base64
            import kotlinx.io.bytestring.*
            var calls = 0
            fun main() {
                calls++
                if (calls == 1) {
                    println(Base64.decodeToByteString("AAA=").size)
                    startuphelper.main()
                    startuphelper.main()
                    main()
                    println(Base64.decodeToByteString("AAA=").size)
                } else {
                    println("reentry:" + calls)
                }
            }
            """,
            """
            package startuphelper
            object Counter { var value = 0 }
            fun main() {
                Counter.value++
                println("helper:" + Counter.value)
            }
            """,
        ], expectedOutput: "2\nhelper:1\nhelper:2\nreentry:2\n2\n",
           moduleName: "ModuleStartupIsolation",
           allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testMutableListAddFirstAddLastExecuteThroughBundledKotlin(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val l = mutableListOf(2, 3)
                l.addFirst(1)
                l.addLast(4)
                println(l)
                val e = mutableListOf<Int>()
                e.addLast(5)
                e.addFirst(0)
                println(e)
                val d = ArrayDeque<Int>()
                d.addFirst(1)
                d.addLast(2)
                println(d)
            }
            """,
            expectedOutput: "[1, 2, 3, 4]\n[0, 5]\n[1, 2]\n",
            moduleName: "KUU1394MutableListEnds",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func testMutableMapRemoveKeyValueExecutesThroughBundledKotlin(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val m = mutableMapOf(1 to "a", 2 to "b")
                println(m.remove(1, "a"))
                println(m.remove(1, "a"))
                println(m.remove(2, "x"))
                println(m.remove(9, "a"))
                val n = mutableMapOf<String, Int?>("a" to null, "b" to 2)
                println(n.remove("a", null))
                println(n.remove("b", null))
                val p: MutableMap<out Int, String> = mutableMapOf(5 to "v")
                println(p.remove(5, "v"))
                println(m)
            }
            """,
            expectedOutput: "true\nfalse\nfalse\nfalse\ntrue\nfalse\ntrue\n{2=b}\n",
            moduleName: "KUU1394MapRemoveKeyValue",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
