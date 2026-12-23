#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4666CharIsSurrogateCompiles() throws {
        let mode: EmitMode = .jvmClass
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
                mode: .jvmClass,
                classpath: [library.path]
            )
            try #require(compilation.1 == 0, "\(compilation.2.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test
    func charIteratorNextLinksAgainstOfficialAndRepositoryStdlibs() throws {
        let mode: EmitMode = .jvmClass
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
                mode: .jvmClass,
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
