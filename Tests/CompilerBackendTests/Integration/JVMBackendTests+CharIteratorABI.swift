#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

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
