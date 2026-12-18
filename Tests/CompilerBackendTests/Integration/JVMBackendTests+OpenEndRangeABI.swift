#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func openEndRangeMembersLinkWithRuntimeOnlyStdlib() throws {
        let runtimes = [try ownStdlibLibrary().path, try m11Runtime()]
        try withWorkspace { root in
            let source = """
            fun main() {
                val range: OpenEndRange<Char> = 'b'..'d'
                println(range.start)
                println(range.endExclusive)
                println('b' in range)
                println('e' in range)
                println(range.isEmpty())
                val empty: OpenEndRange<Char> = 'd'..'b'
                println(empty.isEmpty())
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("main.kt", source)],
                name: "app.jar",
                mode: .jvmJar,
                classpath: []
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            for runtime in runtimes {
                let result = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
                #expect(result.stdout == "b\ne\ntrue\nfalse\nfalse\ntrue\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
