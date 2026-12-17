#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func legacySerializationCallsLinkWithOwnJVMStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.typeOf
            import kotlin.time.Duration.Companion.milliseconds
            import kotlin.time.TimedValue

            fun main() {
                val (value, duration) = TimedValue("talk", 42.milliseconds)
                println(value + "/" + duration.inWholeMilliseconds)
                println(arrayOf("first", null, "first", "second").distinct())
                println(listOf("ab", "ac", "ba").groupingBy { it.first() }.eachCount())
                val type = typeOf<Map<String, Int?>?>()
                println(type)
                println(type.arguments.map { it.type?.isMarkedNullable })
            }
            """.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            let producer = try jvmTool("kotlinc", ["Main.kt", "-d", "consumer.jar"], root: root)
            try #require(producer.exitCode == 0, "\(producer.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar").path
            let reference = try java(["-Xverify:all", "-cp", consumer + ":" + m11Runtime(), "MainKt"])
            let candidate = try java(["-Xverify:all", "-cp", consumer + ":" + stdlib.path, "MainKt"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(candidate.stdout == reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func legacyWhenFlagAllowsDiscardedIncompleteWhenOnly() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            sealed class Result { object Ready : Result(); object Pending : Result() }
            fun observe(callback: (Result) -> Unit) {
                callback(Result.Pending)
                callback(Result.Ready)
            }
            fun main() {
                observe { result -> when (result) { is Result.Ready -> println("ready") } }
                when (false) { true -> error("unexpected true") }
                println("done")
            }
            """
            try assertJVMDiagnosticsInWorkspace(source, root: root, code: "KSWIFTK-SEMA-0071", classpath: [stdlib.path])

            let flags = [CompilerOptions.legacyNonExhaustiveWhenFlag]
            try assertJVMOutputInWorkspace(source, root: root, expected: "ready\ndone\n", flags: flags, classpath: [stdlib.path], useJarLauncher: false)

            let expression = """
            sealed class Result { object Ready : Result(); object Pending : Result() }
            fun value(result: Result): Int = when (result) { is Result.Ready -> 1 }
            """
            try assertJVMDiagnosticsInWorkspace(expression, root: root, code: "KSWIFTK-SEMA-0071", flags: flags, classpath: [stdlib.path])
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func incompatibleLiftedListHintsStopAfterOneRetry(mode: EmitMode) throws {
        for (declaration, callee) in [
            ("fun accepts(values: Iterable<String>) {}", "accepts"),
            ("class Owner { class Nested(val values: Iterable<String>) }", "Owner.Nested"),
        ] {
            try withWorkspace { root in
                let rejected = try compile("""
                \(declaration)
                fun main() { \(callee)(listOf(1)) }
                """, root: root, mode: mode)
                #expect(rejected.0 != 0)
                #expect(rejected.1.contains { $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE")) })
                #expect(!rejected.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
                #expect(!FileManager.default.fileExists(atPath: output.path))
                let accepted = try compile("""
                \(declaration)
                fun main() { \(callee)(listOf("one", "two")) }
                """, root: root, mode: mode)
                #expect(accepted.0 == 0, "\(accepted.1.map(\.message))")
            }
        }
    }
}
#endif
