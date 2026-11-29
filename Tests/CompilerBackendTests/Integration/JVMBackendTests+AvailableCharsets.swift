#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charsetAvailableCharsetsResolvesAndRunsOnJvm() throws {
        try withWorkspace { root in
            let source = """
            import java.nio.charset.Charset
            import java.util.SortedMap

            fun main() {
                val available: SortedMap<String, Charset> = Charset.availableCharsets()
                println(available.containsKey("UTF-8"))
                println(available["ISO-8859-1"]?.name())
            }
            """
            let (app, status, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "available-charsets.jar"
            )
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path, "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "true\nISO-8859-1\n")
        }
    }
}
#endif
