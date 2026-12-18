@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testStringJoinerMergeCollapsesElementsLikeJvm() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu4450_stringjoiner_merge.kt", file: #filePath),
            expectedOutput: """
            a, b, x,y
            p|q|r|s
            m-n
            keep
            i+j
            [x,y]
            [x,y,z]
            3
            1;2.3;4

            """,
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testJsMapViewSharesBackingAndConversionsAreCopies(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsCollectionsApi::class)

            import kotlin.js.collections.JsMap
            import kotlin.js.collections.toMap
            import kotlin.js.collections.toMutableMap

            fun main() {
                val backing = mutableMapOf<String?, Int?>("a" to 1, "b" to null, null to 4)
                val view: JsMap<String?, Int?> = backing.asJsMapView()
                val snapshot = view.toMap()
                val copy = view.toMutableMap()

                backing["a"] = 7
                backing["c"] = 3
                backing.remove("b")
                println("${view.toMap().size}:${view.toMap()["a"]}:${view.toMap().containsKey("b")}:${view.toMap()["c"]}:${view.toMap()[null]}")

                copy.clear()
                println("${backing.size}:${snapshot.size}:${snapshot["a"]}:${copy.size}")
                backing.clear()
                println(view.toMap().size)

                val empty = mutableMapOf<String, Int>().asJsMapView()
                println(empty.toMap().size)
            }
            """,
            expectedOutput: "3:7:false:3:4\n3:3:1:0\n0\n0\n",
            moduleName: "KUU1608JsMapView",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testJsReadonlyArrayViewSharesBackingAndConversionsAreCopies(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            @file:OptIn(kotlin.js.ExperimentalJsExport::class, kotlin.js.ExperimentalJsCollectionsApi::class)

            import kotlin.js.collections.JsReadonlyArray
            import kotlin.js.collections.toList
            import kotlin.js.collections.toMutableList

            fun main() {
                val backing = mutableListOf<Int?>(1, null, 3, 4)
                val view: JsReadonlyArray<Number?> = backing.asJsReadonlyArrayView()
                val snapshot = view.toList()
                val copy = view.toMutableList()

                backing[0] = 7
                backing.add(5)
                println("${view.toList().joinToString(",")}:${snapshot.joinToString(",")}:${copy.size}")

                copy.clear()
                println("${backing.size}:${snapshot.size}:${copy.size}")

                val immutableView = listOf(1, 2, 3, 4).asJsReadonlyArrayView()
                println(immutableView.toList().joinToString(","))

                val empty = listOf<Int>().asJsReadonlyArrayView()
                println(empty.toList().size)
            }
            """,
            expectedOutput: "7,null,3,4,5:1,null,3,4:4\n5:4:0\n1,2,3,4\n0\n",
            moduleName: "KUU1610JsReadonlyArrayView",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
