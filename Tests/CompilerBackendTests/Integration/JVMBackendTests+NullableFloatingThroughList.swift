#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func nullableCollectionAndMapIsNullOrEmptyGuardsMatchKotlinc() throws {
        try withWorkspace { root in
            try runM11(
                """
                fun main() {
                    val populatedMap: Map<String, Int>? = mapOf("a" to 1)
                    println(populatedMap.isNullOrEmpty())
                    if (populatedMap.isNullOrEmpty()) {
                        println("map-empty")
                    } else {
                        println(populatedMap.containsKey("a"))
                        println(populatedMap["a"])
                    }
                    val emptyMap: Map<String, Int>? = emptyMap()
                    println(emptyMap.isNullOrEmpty())
                    val absentMap: Map<String, Int>? = null
                    println(absentMap.isNullOrEmpty())
                    if (!absentMap.isNullOrEmpty()) println(absentMap.size) else println("absent-null")
                    val populatedList: List<Int>? = listOf(1, 2)
                    println(populatedList.isNullOrEmpty())
                    if (populatedList.isNullOrEmpty()) {
                        println("list-empty")
                    } else {
                        println(populatedList.contains(2))
                    }
                    val absentList: List<Int>? = null
                    println(absentList.isNullOrEmpty())
                }
                """,
                expected: "false\ntrue\n1\ntrue\ntrue\nabsent-null\nfalse\ntrue\ntrue\n",
                mode: .jvmClass,
                root: root
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func nullableListRemovalMatchesPrecompiledKotlin() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
                fun main() {
                    val items = mutableListOf<String?>(null, "left", "right")
                    println(items.removeFirstOrNull())
                    println(items.size)
                    println(items.removeLastOrNull())
                    println(items.removeFirstOrNull())
                    println(items.removeFirstOrNull())
                    println(items.removeLastOrNull())
                }
                """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [stdlib.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            _ = try jvmTool("kotlinc", ["Main.kt", "-d", "precompiled.jar"], root: root)
            for consumer in [app, root.appendingPathComponent("precompiled.jar")] {
                let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + stdlib.path, "MainKt"])
                #expect(run.stdout == "null\n2\nright\nleft\nnull\nnull\n")
                #expect(run.stderr.isEmpty)
            }
        }
    }
}
#endif
