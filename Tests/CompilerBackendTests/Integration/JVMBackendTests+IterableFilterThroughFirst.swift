#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func iterableFilterNotWorksWithBundledJVMStdlib() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun stop(values: Iterable<String?>): String {
                values.filterNot { if (it == null) return "early" else false }
                return "finished"
            }
            fun main() {
                val values: Iterable<String?> = listOf("first", null, "second", "first")
                println(values.filterNot { it == "first" })
                println(values.filterNot { true })
                println(emptyList<String>().filterNot { error("must not run") })
                println(stop(values))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [own.path], expected: "[null, second]\n[]\n[]\nearly\n")

            let caller = """
            import java.util.Arrays;
            import kotlin.collections.CollectionsKt;

            public class Caller {
                public static void main(String[] args) {
                    System.out.println(CollectionsKt.filterNot(Arrays.asList(1, 2, 3), n -> n > 1));
                }
            }
            """
            try caller.write(to: root.appendingPathComponent("Caller.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-cp", own.path, "Caller.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let javaCall = try java(["-Xverify:all", "-cp", root.path + ":" + own.path, "Caller"])
            #expect(javaCall.stdout == "[1]\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterableFirstOrNullPredicateStopsAtFirstMatch(mode: EmitMode) throws {
        try runRuntimeParity("""
        enum class Room { NORTH, SOUTH }

        fun containsSouth(rooms: Iterable<Room>): Boolean {
            rooms.firstOrNull { if (it == Room.SOUTH) return true; false }
            return false
        }

        fun main() {
            println(Room.entries.firstOrNull { it.name == "SOUTH" })
            println(Room.entries.firstOrNull { it.name == "WEST" })
            val visited = mutableListOf<String?>()
            val rooms: Iterable<String?> = listOf(null, "north", "south")
            println(rooms.firstOrNull { visited.add(it); it != null })
            println(visited)
            println(emptyList<String>().firstOrNull { visited.add(it); true })
            println(visited)
            println(containsSouth(Room.entries))
        }
        """, expected: "SOUTH\nnull\nnorth\n[null, north]\nnull\n[null, north]\ntrue\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func iterableFirstPredicatePreservesInlineAndFailureContracts(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("iterableFirstPredicateContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("iterableFirstPredicateContracts.out"), encoding: .utf8)
        try runRuntimeParity(source, expected: expected, mode: mode)
        
    }

    @Test
    func iterableFirstPredicateExposesTheOfficialJavaABI() throws {
        try withWorkspace { root in
            let library = try ownStdlibLibrary()
            try """
            import java.util.Arrays;
            import kotlin.jvm.functions.Function1;
            public class FirstConsumer {
                public static void main(String[] args) {
                    Function1<Integer, Boolean> match = value -> value == 2;
                    System.out.println(kotlin.collections.CollectionsKt.first(Arrays.asList(1, 2, 3), match));
                }
            }
            """.write(to: root.appendingPathComponent("FirstConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", library.path, "FirstConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + library.path, "FirstConsumer"])
            #expect(result.stdout == "2\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
