#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedContextCallEmitsValuesInDescriptorOrder() throws {
        try withWorkspace { root in
            let provider = """
            package fixture

            class Token(val value: String)
            context(token: Token, suffix: String)
            fun label(prefix: String): String = prefix + token.value + suffix
            inline fun <T, R> inContext(value: T, action: context(T) () -> R): R = action(value)
            """
            try provider.write(to: root.appendingPathComponent("ContextApi.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["ContextApi.kt", "-d", "provider.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let library = root.appendingPathComponent("provider.jar")
            let consumer = """
            import fixture.Token
            import fixture.inContext
            import fixture.label

            fun main() {
                inContext(">") {
                    inContext(Token("context")) {
                        println(label("<"))
                    }
                }
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", consumer)], name: "app.jar", classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let classpath = [app.path, library.path, try m11Runtime()].joined(separator: ":")
            let run = try java(["-cp", classpath, "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "<context>\n")
        }
    }
}
#endif
