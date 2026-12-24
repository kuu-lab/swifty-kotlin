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
    @Test
    func numericToDurationUsesLongCarrierWithOnlyDependencyClasspath() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            try "public class Helper {}".write(to: root.appendingPathComponent("Helper.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Helper.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration
            fun main() {
                val a = 30.toDuration(DurationUnit.SECONDS)
                val b = 1_234_567_890_123L.toDuration(DurationUnit.NANOSECONDS)
                val c = 1.25.toDuration(DurationUnit.SECONDS)
                println(a.inWholeSeconds)
                println(b.inWholeNanoseconds)
                println(c.inWholeMilliseconds)
                println((-2).toDuration(DurationUnit.MINUTES).inWholeSeconds)
                println(Double.POSITIVE_INFINITY.toDuration(DurationUnit.SECONDS).isInfinite())
                val nullable: Duration? = 7.toDuration(DurationUnit.SECONDS)
                println(nullable?.inWholeSeconds)
                val aggregate = listOf(1.toDuration(DurationUnit.SECONDS), 2L.toDuration(DurationUnit.SECONDS), 0.5.toDuration(DurationUnit.SECONDS))
                println(aggregate.map { it.inWholeMilliseconds })
                try {
                    Double.NaN.toDuration(DurationUnit.SECONDS)
                    println("wrong")
                } catch (_: IllegalArgumentException) {
                    println("nan rejected")
                }
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "duration-classes", mode: .jvmClass, classpath: [dependency])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let abi = try jvmTool("javap", ["-c", "-p", "-classpath", app.path, "MainKt"], root: root)
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            for parameter in ["I", "J", "D"] {
                #expect(abi.stdout.contains("kotlin/time/DurationKt.toDuration:(\(parameter)Lkotlin/time/DurationUnit;)J"))
                #expect(!abi.stdout.contains("kotlin/time/DurationKt.toDuration:(\(parameter)Lkotlin/time/DurationUnit;)Lkotlin/time/Duration;"))
            }
            for runtime in [official, own.path] {
                let run = try java(["-Xverify:all", "-cp", [app.path, dependency, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "30\n1234567890123\n1250\n-120\ntrue\n7\n[1000, 2000, 500]\nnan rejected\n")
            }
        }
    }
}
#endif
