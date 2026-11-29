#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4638CharProgressionStepRunsAgainstRepositoryStdlib(mode: EmitMode) throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            fun main() {
                try {
                    val chars: CharRange = 'a'..'e'
                    val open: OpenEndRange<Char> = chars
                    println(open.start)
                    println(('a'..'e' step 2).iterator().nextChar())
                    println(('a'..'e' step 2).toList())
                    println((CharProgression.fromClosedRange('f', 'a', -1) step 2).toList())
                } catch (e: Throwable) {
                    println("ERR:" + (e.message ?: "<null>"))
                }
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("hello.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: [library.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let execution = try java(["-cp", app.0.path + ":" + library.path, "HelloKt"])
            #expect(execution.stdout == "a\na\n[a, c, e]\n[f, d, b]\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
