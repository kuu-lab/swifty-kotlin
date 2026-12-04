#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedContextFunctionsKeepTopLevelAndFacadeCallsAligned() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            @file:JvmName("ContextApi")
            package fixture

            context(prefix: String)
            fun append(suffix: String): String = prefix + suffix

            context(prefix: String)
            fun Int.appendNumber(suffix: String): String = prefix + this.toString() + suffix
            """
            try provider.write(to: root.appendingPathComponent("ContextApi.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["-Xcontext-parameters", "ContextApi.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
                import fixture.ContextApi
                import fixture.append
                import fixture.appendNumber

                fun main() {
                    println(with("top-") { append("level") })
                    println(ContextApi.append("facade-", "member"))
                    println(with("extension-") { 7.appendNumber("-implicit") })
                    println(ContextApi.appendNumber("facade-", 8, "-explicit"))
                }
                """
            let classpath = [library.path, own.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + classpath).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "top-level\nfacade-member\nextension-7-implicit\nfacade-8-explicit\n")
        }
    }
}
#endif
