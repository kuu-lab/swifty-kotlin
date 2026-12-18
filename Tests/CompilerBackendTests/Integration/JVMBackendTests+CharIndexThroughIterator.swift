#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledCharIndexOfAnyLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val value: CharSequence = "https://test"
                println(value.indexOfAny(charArrayOf('/', ':')))
                println(value.indexOfAny(charArrayOf('/'), startIndex = 7))
                println(value.indexOfAny(charArrayOf('H'), startIndex = -2, ignoreCase = true))
                println(value.indexOfAny(charArrayOf('H')))
                println(value.indexOfAny(charArrayOf(), startIndex = value.length))
            }
            """
            try source.write(to: root.appendingPathComponent("IndexOfAny.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["IndexOfAny.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "IndexOfAnyKt"])
            #expect(run.stdout == "5\n7\n0\n-1\n-1\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4666CharIsSurrogateCompiles(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println('\\uD7FF'.isSurrogate())
                println('\\uD800'.isSurrogate())
                println('\\uDFFF'.isSurrogate())
                println('\\uE000'.isSurrogate())
                println('A'.isSurrogate())
            }
            """
            let compilation = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: [library.path]
            )
            try #require(compilation.1 == 0, "\(compilation.2.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func charIteratorNextLinksAgainstOfficialAndRepositoryStdlibs(mode: EmitMode) throws {
        let runtimes = [try ownStdlibLibrary().path, try m11Runtime()]
        try withWorkspace { root in
            let source = """
            fun main() {
                println(('a'..'c').iterator().next())
                println(('a'..'c' step 2).iterator().nextChar())
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("main.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: []
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            for runtime in runtimes {
                let result = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
                #expect(result.stdout == "a\na\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
