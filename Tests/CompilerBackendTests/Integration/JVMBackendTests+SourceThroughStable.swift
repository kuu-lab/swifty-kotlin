#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func sourceComposeParametersKeepTheirJVMTypeAcrossLambdaCapture() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root, stdlib: stdlib)
            let classpath = [runtime.path, stdlib.path]
            let source = """
            import androidx.compose.runtime.Composable
            import androidx.compose.runtime.currentComposer
            import androidx.compose.ui.platform.ComposeView
            import fixture.Bridge

            @Composable fun invokeContent(content: @Composable () -> Unit) { content() }
            @Composable fun forward(content: @Composable () -> Unit) {
                ComposeView().setContent { invokeContent(content) }
            }
            @Composable fun screen() {
                val label = "rendered"
                forward {
                    println(label)
                    Bridge.depth(currentComposer)
                }
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            try """
            public final class Driver {
                public static void main(String[] args) {
                    ScreenKt.screen(fixture.Bridge.COMPOSER, 0);
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let cp = ([app.path] + classpath).joined(separator: ":")
            let driver = try jvmTool("javac", ["-cp", cp, "Driver.java"], root: root)
            try #require(driver.exitCode == 0, "\(driver.stderr)")
            let run = try java(["-Xverify:all", "-cp", cp + ":" + root.path, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "rendered\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func aNonNullAssertionNarrowsAStableProperty() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            data class Entry(val values: List<Int>?)
            fun Entry.items(): List<Int> {
                val first = values!![0]
                val second = values[1]
                return listOf(first, second)
            }
            fun main() = println(Entry(listOf(1, 2)).items().joinToString())
            """
            let classpath = [stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let result = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "MainKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "1, 2\n")

            let rejected = """
            class Entry(var values: List<Int>?)
            fun Entry.bad(): Int {
                values!![0]
                return values[1]
            }
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }
}
#endif
