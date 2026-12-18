#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedGenericExtensionsResolveThroughTheirMultifileFacade() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let header = "@file:JvmName(\"Queries\")\n@file:JvmMultifileClass\npackage api\n"
            let first = header + "fun <T> List<T>.itemAt(index: Int = 0): T = this[index]\n"
            let second = header + """
            fun <T, R> T.project(transform: (T) -> R): R = transform(this)
            fun <T, R> T.projectSuspending(transform: suspend (T) -> R): suspend () -> R =
                { transform(this) }
            """
            try first.write(to: root.appendingPathComponent("First.kt"), atomically: true, encoding: .utf8)
            try second.write(to: root.appendingPathComponent("Second.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["First.kt", "Second.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.itemAt
            import api.project
            import api.projectSuspending
            suspend fun main() {
                println(listOf("first", "second").itemAt())
                println(listOf(2, 5).itemAt(1).project { it * 3 })
                val transform = 3.projectSuspending { it + 5 }
                println(transform())
            }
            """
            let classpath = [library.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + classpath).joined(separator: ":"), "MainKt"])
            #expect(run.stdout == "first\n15\n8\n")
            let bytecode = try jvmTool("javap", ["-c", "-classpath", app.path, "MainKt"], root: root)
            #expect(bytecode.stdout.contains("api/Queries.itemAt$default:"))
            #expect(bytecode.stdout.contains("api/Queries.project:"))
        }
    }
}

extension JVMBackendTests {
    @Test
    func multilineElvisAfterTrailingLambda() throws {
        try withWorkspace { root in
            try runM11("""
            fun parse(input: String): String =
                input.takeIf { it.isNotEmpty() }
                    ?: "empty"

            fun main() {
                println(parse("value"))
                println(parse(""))
                val filter: (String, (String) -> Boolean) -> String? = String::takeIf
                println(filter("reference") { it.isNotEmpty() })
                println(filter("reference") { it.isEmpty() })
            }
            """, expected: "value\nempty\nreference\nnull\n", mode: .jvmJar, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func multilineDelimitedBinaryExpressions(mode: EmitMode) throws {
        try assertJVM("""
        fun identity(x: Int): Int = x
        fun main() {
            println(if (1
                == 1) 7 else 9)
            println((2
                + 3
                * 4))
            println(identity(10
                - 3))
            val values = intArrayOf(10, 20)
            println(values[0
                + 1])
            val n = 1
            + 2
            println(n)
            println(identity({
                val x = 4
                + 5
                x
            }()))
        }
        """, "7\n14\n7\n20\n1\n4\n", mode: mode)
    }
}
#endif
