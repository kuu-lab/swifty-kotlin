#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func bundledJVMComparisonHelpers() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let repositoryRoot = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            let comparisonsDirectory = repositoryRoot
                .appendingPathComponent("Sources/CompilerCore/Stdlib/jvm/kotlin/comparisons")
            let collectionsDirectory = repositoryRoot
                .appendingPathComponent("Sources/CompilerCore/Stdlib/jvm/kotlin/collections")
            let comparisons = try String(
                contentsOf: comparisonsDirectory.appendingPathComponent("Comparisons.kt"),
                encoding: .utf8
            )
            let factories = try String(
                contentsOf: comparisonsDirectory.appendingPathComponent("ComparisonFactories.kt"),
                encoding: .utf8
            )
            let comparisonsWith = try String(
                contentsOf: collectionsDirectory.appendingPathComponent("ComparisonsWith.kt"),
                encoding: .utf8
            )
            let runtime = try m11Runtime()

            let source = """
            fun main() {
                println(compareValues(3, 3))
                val comparator = compareBy<String> { it.length }.thenBy { it }
                println(comparator.compare("bb", "ba"))
                val sorted = java.util.ArrayList<String>()
                sorted.add("bb")
                sorted.add("a")
                java.util.Collections.sort(sorted, comparator)
                println(sorted)
                println(maxOf(1, 5, 3))
                println(minOf("x", "y"))
                println(maxOf(0.0 / 0.0, 1.0))
                println(compareValuesBy("a", "bb", { value: String -> value.length }))
                println(maxOf("x", "y", comparator = reverseOrder<String>()))
                println(minOf("x", "y", comparator = reverseOrder<String>()))
                val numbers = java.util.ArrayList<Int>()
                numbers.add(1)
                numbers.add(5)
                numbers.add(3)
                println(numbers.maxOfWith(naturalOrder<Int>()) { it })
                println(numbers.minOfWith(naturalOrder<Int>()) { it })
                println(java.util.ArrayList<Int>().maxOfWithOrNull(naturalOrder<Int>()) { it })
            }
            """
            let app = try m22Build(
                root: root,
                sources: [
                    ("Comparator.kt", "package kotlin\nfun interface Comparator<T> : java.util.Comparator<T>"),
                    ("Comparisons.kt", comparisons),
                    ("ComparisonFactories.kt", factories),
                    ("ComparisonsWith.kt", comparisonsWith),
                    ("Main.kt", source),
                ],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: .jvmClass,
                classpath: runtime.components(separatedBy: ":")
            )
            let errors = app.2.filter { $0.severity == .error }.map { diagnostic in
                "\(diagnostic.code)@\(diagnostic.primaryRange?.start.offset ?? -1): \(diagnostic.message)"
            }
            try #require(app.1 == 0, "\(errors)")

            let execution = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "0\n1\n[a, bb]\n5\nx\nNaN\n-1\nx\ny\n5\n1\nnull\n")
            #expect(execution.stderr.isEmpty)
            // Real platform producer source emits both public facade wrappers
            // without removing the implementation part's existing ABI.
            let facade = try javap(["-p", "-s", "-classpath", app.0.path, "kotlin.comparisons.ComparisonsKt"])
            let part = try javap(["-p", "-s", "-classpath", app.0.path, "kotlin.comparisons.ComparisonsKt__ComparisonsKt"])
            #expect(facade.exitCode == 0)
            #expect(part.exitCode == 0)
            for result in [facade, part] {
                #expect(result.stdout.contains("java.util.Comparator<T> naturalOrder();"))
                #expect(result.stdout.contains("java.util.Comparator<T> reverseOrder();"))
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func comparatorOrderFactoriesUsePublicFacade(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            import kotlin.comparisons.*
            fun main() {
                val natural: Comparator<Int> = naturalOrder<Int>()
                val reverse: Comparator<Int> = reverseOrder<Int>()
                val inferred: Comparator<Int> = naturalOrder()
                val inferredReverse: Comparator<Int> = reverseOrder()
                println(natural.compare(1, 2))
                println(reverse.compare(1, 2))
                println(inferred.compare(1, 2))
                println(inferredReverse.compare(1, 2))
            }
            """
            let compilation = try compile(source, root: root, mode: mode)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let bytecode = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            for name in ["naturalOrder", "reverseOrder"] {
                #expect(bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt.\(name):()Ljava/util/Comparator;"))
                #expect(!bytecode.stdout.contains("kotlin/comparisons/ComparisonsKt__ComparisonsKt.\(name):"))
            }
            let runtime = try m11Runtime()
            let generated = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(generated.exitCode == 0, "\(generated.stderr)")
            #expect(generated.stdout == "-1\n1\n-1\n1\n")
            let reference = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let official = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout == generated.stdout)
        }
    }
}
#endif
