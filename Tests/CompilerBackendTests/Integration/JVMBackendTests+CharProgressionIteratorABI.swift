#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionIteratorMatchesRuntimeABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val progression: CharProgression = CharRange('a', 'c')
                val iterator: kotlin.collections.CharIterator = progression.iterator()
                println(iterator.nextChar())
                println(iterator.nextChar())
            }
            """
            let app = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let result = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(result.stdout == "a\nb\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
