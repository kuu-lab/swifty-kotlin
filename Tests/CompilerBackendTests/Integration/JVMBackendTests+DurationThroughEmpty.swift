#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledDurationSubtractionAndNegationLinkAgainstOwnStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.time.Duration
            import kotlin.time.Duration.Companion.milliseconds
            import kotlin.time.Duration.Companion.nanoseconds

            fun main() {
                val difference = 7.milliseconds - 5.nanoseconds
                println(difference.inWholeNanoseconds)
                println((-difference).inWholeNanoseconds)
                println((-Duration.ZERO).inWholeNanoseconds)
                println(-Duration.INFINITE)
                println(Duration.INFINITE - 5.nanoseconds)
                try {
                    println(Duration.INFINITE - Duration.INFINITE)
                } catch (_: IllegalArgumentException) {
                    println("undefined")
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "6999995\n-6999995\n0\n-Infinity\nInfinity\nundefined\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func elvisEarlyExitNarrowsThroughSafeAccessAndImmutableAlias() throws {
        try withWorkspace { root in
            let main = """
            class Record(val value: String)
            class Item(val record: Record, val label: String)
            fun display(input: Any) {
                val record = (input as? Item)?.record
                val value = record?.value ?: return
                println(input.label + ":" + record.value + ":" + value)
            }
            fun main() {
                display(Item(Record("ok"), "item"))
                display(42)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", main)], expected: "item:ok:ok\n")

            let rejected = """
            class Record(val value: String)
            class Item(val record: Record, val label: String)
            fun display(input: Any) {
                var current = input
                val record = (current as? Item)?.record
                current = Any()
                val value = record?.value ?: return
                println(current.label + value)
            }
            """
            let (_, status, errors) = try m22Build(root: root, sources: [("Wrong.kt", rejected)], name: "wrong.jar")
            #expect(status != 0)
            #expect(errors.contains { $0.message.contains("label") })
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func emptyCollectionFactoriesUsePublicABI(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                println(emptyList<Int>() === listOf<Int>())
                println(emptySet<Int>() === setOf<Int>())
                println(emptyMap<Int, Int>() === mapOf<Int, Int>())
            }
            """, expected: "true\ntrue\ntrue\n", mode: mode, root: root)
        }
    }
}
#endif
