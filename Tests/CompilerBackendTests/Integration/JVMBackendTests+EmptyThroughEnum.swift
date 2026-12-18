#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func companionWithoutBodyEmitsDefaultAndNamedSingletons(mode: EmitMode) throws {
        try runRuntimeParity("""
        data class Schedule(val count: Int) {
            companion object
        }

        class Room {
            companion object Factory
            fun number(): Int = 42
        }

        fun Schedule.Companion.empty(): Schedule = Schedule(0)
        fun Room.Factory.create(): Room = Room()

        fun main() {
            println(Schedule.empty().count)
            println(Room.create().number())
        }
        """, expected: "0\n42\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test
    func enumComparisonOperatorsEmitEnumCompareTo() throws {
        try withWorkspace { root in
            let source = """
            enum class E { A, B, C }
            fun main() {
                println(E.A < E.B)
                println(E.B <= E.B)
                println(E.C > E.A)
                println(E.C >= E.C)
                println(E.A > E.B)
                println(E.C <= E.A)
                println(E.A.compareTo(E.C))
                println(true < false)
                println(false < true)
                println(true > false)
            }
            """
            let expected = "true\ntrue\ntrue\ntrue\nfalse\nfalse\n-2\nfalse\ntrue\ntrue\n"
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let result = try compile(source, root: root, mode: mode)
                let diagnostics = result.1.map(\.message).joined(separator: "\n")
                try #require(result.0 == 0, Comment(rawValue: diagnostics))

                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func plainEnumEntriesInheritEnumCompareTo(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            enum class DeprecationLevel { WARNING, ERROR, HIDDEN }
            fun main() {
                println(DeprecationLevel.WARNING)
                println(DeprecationLevel.HIDDEN.compareTo(DeprecationLevel.WARNING))
            }
            """, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            #expect(!result.1.contains { $0.code == "KSWIFTK-SEMA-ABSTRACT" })
            let arguments = mode == .jvmJar
                ? ["-jar", root.appendingPathComponent("hello.jar").path]
                : ["-cp", root.appendingPathComponent("classes").path, "HelloKt"]
            let execution = try java(arguments)
            #expect(execution.stdout == "WARNING\n2\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmEnumEntriesFindReturnsFirstMatchAndStopsInvokingPredicate() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel { BLOG, VIDEO, PODCAST }
        fun main() {
            var calls = 0
            println(Channel.entries.find { calls += 1; it == Channel.VIDEO })
            println(calls)
            println(Channel.entries.find { false })
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\n2\nnull\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
