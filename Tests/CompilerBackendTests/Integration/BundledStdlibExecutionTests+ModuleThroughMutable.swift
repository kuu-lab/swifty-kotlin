import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true])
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

    @Test(arguments: [false, true])
    func mutableListReplaceAllUpdatesInOrderUntilTheCallbackFails(useArtifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import java.util.function.UnaryOperator

            fun byFunction(values: MutableList<Int>, transform: (Int) -> Int) {
                values.replaceAll(transform)
            }

            fun bySam(values: MutableList<Int>, op: UnaryOperator<Int>) {
                values.replaceAll(op)
            }

            fun main() {
                val values = mutableListOf(3, 1, 2)
                val delta = 10
                values.replaceAll {
                    println(it)
                    it + delta
                }
                println(values)
                byFunction(values) { it * 2 }
                println(values)
                bySam(values, UnaryOperator { it - 1 })
                println(values)
                val empty = mutableListOf<Int>()
                empty.replaceAll { println("unexpected"); it }
                println(empty)

                val prefix = mutableListOf(1, 2, 3, 4)
                try {
                    prefix.replaceAll {
                        if (it == 3) throw IllegalStateException("third")
                        it * 10
                    }
                } catch (failure: IllegalStateException) {
                    println(prefix)
                }
            }
            """,
            expectedOutput: """
            3
            1
            2
            [13, 11, 12]
            [26, 22, 24]
            [25, 21, 23]
            []
            [10, 20, 3, 4]

            """,
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}
