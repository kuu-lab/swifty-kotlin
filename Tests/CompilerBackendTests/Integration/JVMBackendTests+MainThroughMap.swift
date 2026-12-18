#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func mainReceivesCommandLineArguments(mode: EmitMode, withNoArgumentMain: Bool) throws {
        try withWorkspace { root in
            let mainWithArguments = """
            fun main(args: Array<String>) {
                println(args.size)
                for (arg in args) {
                    println(arg)
                }
            }
            """
            let source = withNoArgumentMain
                ? "fun main() { println(\"no arguments\") }\n" + mainWithArguments
                : mainWithArguments
            let result = try compile(source, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let launch = mode == .jvmJar ? ["-jar", artifact] : ["-cp", artifact, "HelloKt"]
            for (argv, expected) in [
                ([], "0\n"),
                (["a b", "c"], "2\na b\nc\n"),
                (["", "a b", ""], "3\n\na b\n\n"),
            ] {
                let execution = try java(launch + argv)
                #expect(execution.stdout == expected, "argv = \(argv)")
                #expect(execution.stderr.isEmpty)
            }

            let inspection = try javap(["-p", "-s", "-classpath", artifact, "HelloKt"])
            let descriptors = inspection.stdout.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            #expect(descriptors.filter { $0 == "descriptor: ([Ljava/lang/String;)V" }.count == 1)
            #expect(descriptors.contains("descriptor: ()V") == withNoArgumentMain)
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledMapAsSequenceReadsLiveEntries() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun main() {
                val values = linkedMapOf("first" to 1, "second" to 2)
                val entries = values.asSequence()
                values.put("third", 3)
                println(entries.joinToString { it.key + "=" + it.value })
                values.remove("second")
                println(entries.map { it.key }.toList())
                println(emptyMap<String, Int>().asSequence().count())
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "first=1, second=2, third=3\n[first, third]\n0\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mapIsNotEmptyMatchesKotlinc(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val maps: List<Map<String, String?>> = listOf(emptyMap(), mapOf("key" to null))
                println(maps.filter { it.isNotEmpty() }.size)
                val empty: Map<*, *> = maps[0]
                println(empty.isNotEmpty())
                val populated = maps[1]
                println(populated.isNotEmpty())
                val predicate: () -> Boolean = populated::isNotEmpty
                println(predicate())
            }
            """, expected: "1\nfalse\ntrue\ntrue\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    // Map.Entry.component1/component2 used to be declared twice for JVM consumers
    // (collections.kt and map-operators.kt), so explicit calls were ambiguous.
    @Test
    func mapEntryExplicitComponentCallsResolveOnOwnAndOfficialRuntimes() throws {
        try runRuntimeParity("""
        fun main() {
            val values = linkedMapOf("a" to 1, "b" to 2)
            for (entry in values.entries) {
                println(entry.component1())
                println(entry.component2())
            }
            val (key, value) = values.entries.first()
            println("$key=$value")
        }
        """, expected: "a\n1\nb\n2\na=1\n", mode: .jvmJar)
        
    }
}
#endif
