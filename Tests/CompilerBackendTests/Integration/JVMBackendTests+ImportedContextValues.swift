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
            """
            try provider.write(to: root.appendingPathComponent("ContextApi.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["ContextApi.kt", "-d", "provider.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let library = root.appendingPathComponent("provider.jar")
            let consumer = """
            import fixture.Token
            import fixture.label

            context(suffix: String, token: Token)
            fun render(): String = label("<")
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", consumer)], name: "app.jar", classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            try """
            import fixture.Token;
            public final class Driver {
                public static void main(String[] args) {
                    System.out.println(MainKt.render(">", new Token("context")));
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let classpath = [app.path, library.path, try m11Runtime()].joined(separator: ":")
            let driver = try jvmTool("javac", ["-cp", classpath, "-d", ".", "Driver.java"], root: root)
            try #require(driver.exitCode == 0, "\(driver.stderr)")
            let run = try java(["-cp", root.path + ":" + classpath, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "<context>\n")
        }
    }
}
#endif
