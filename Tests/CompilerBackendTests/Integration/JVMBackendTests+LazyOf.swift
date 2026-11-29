#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func lazyOfAndGetValueLinkAgainstOwnAndOfficialStdlibs() throws {
        let ownStdlib = try ownStdlibLibrary()
        let officialStdlib = try m11Runtime()
        let configurations: [([String], String)] = [
            ([], ownStdlib.path),
            ([], officialStdlib),
            ([ownStdlib.path], ownStdlib.path),
            (officialStdlib.components(separatedBy: ":"), officialStdlib),
        ]
        try withWorkspace { root in
            let source = """
            val sampleProperty = 0
            fun Lazy<Int>.readValue() = getValue(null, ::sampleProperty)

            suspend fun main() {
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
                println(read is kotlin.reflect.KFunction<*>)
                println(inferred.readValue())
                val readUnit: (Lazy<Unit>, Any?, kotlin.reflect.KProperty<*>) -> Unit = Lazy<Unit>::getValue
                readUnit(lazy { println("unit-init") }, null, ::sampleProperty)
                val suspendedRead: suspend (Lazy<Int>, Any?, kotlin.reflect.KProperty<*>) -> Int = Lazy<Int>::getValue
                println(suspendedRead(inferred, null, ::sampleProperty))
                println(suspendedRead is kotlin.reflect.KFunction<*>)
                val suspendedUnitRead: suspend (Lazy<Unit>, Any?, kotlin.reflect.KProperty<*>) -> Unit = Lazy<Unit>::getValue
                suspendedUnitRead(lazy { println("suspend-unit-init") }, null, ::sampleProperty)
            }
            """
            for (index, configuration) in configurations.enumerated() {
                let app = try m22Build(
                    root: root,
                    sources: [("main.kt", source)],
                    name: "app-\(index).jar",
                    classpath: configuration.0
                )
                try #require(app.1 == 0, "configuration \(index): \(app.2.map(\.message))")

                let result = try java(["-cp", app.0.path + ":" + configuration.1, "MainKt"])
                #expect(result.stdout == "42\ntrue\n99\n7\n11\n7\n7\ntrue\n7\nunit-init\n7\nfalse\nsuspend-unit-init\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
