#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func lazyOfAndGetValueLinkAgainstOwnAndOfficialStdlibs() throws {
        let runtimes = [try ownStdlibLibrary().path, try m11Runtime()]
        try withWorkspace { root in
            let source = """
            val sampleProperty = 0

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
                println(inferred.getValue(null, ::sampleProperty))
                val read: (Lazy<Int>, Any?, kotlin.reflect.KProperty<*>) -> Int = Lazy<Int>::getValue
                println(read(inferred, null, ::sampleProperty))
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("main.kt", source)],
                name: "app.jar",
                classpath: []
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            for runtime in runtimes {
                let result = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
                #expect(result.stdout == "42\ntrue\n99\n7\n11\n7\n7\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
