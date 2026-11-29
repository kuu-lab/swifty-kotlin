#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func lazyOfLinksAgainstOwnStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val direct = lazy { 42 }
                println(direct.value)
                val explicitlyTyped: Lazy<Int> = lazyOf(99)
                println(explicitlyTyped.isInitialized())
                println(explicitlyTyped.value)
                val inferred = lazyOf(7)
                println(inferred.value)
                val make: (Int) -> Lazy<Int> = ::lazyOf
                println(make(11).value)
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("main.kt", source)],
                name: "app.jar",
                classpath: [library.path]
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            let result = try java(["-cp", app.0.path + ":" + library.path, "MainKt"])
            #expect(result.stdout == "42\ntrue\n99\n7\n11\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
