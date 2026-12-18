#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func composableDefaultAndBodyKeepNamedContextParameters() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root)
            let source = """
                import androidx.compose.runtime.Composable

                context(prefix: String)
                @Composable fun Screen(count: Int = prefix.length): String = prefix + count

                context(prefix: String)
                @Composable fun Root(): String = Screen()
                """
            let classpath = [runtime.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            try """
                import fixture.Bridge;
                public final class Driver {
                    public static void main(String[] args) {
                        System.out.println(ScreenKt.Root("prefix-", Bridge.COMPOSER, 0));
                    }
                }
                """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([app.path] + classpath).joined(separator: ":")
            let compiled = try jvmTool("javac", ["-cp", runClasspath, "-d", "driver", "Driver.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let driver = root.appendingPathComponent("driver").path
            let run = try java(["-cp", runClasspath + ":" + driver, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "prefix-7\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func objectArrayLastIndexAndDoubleCoerceInLinkPrecompiledKotlin() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
                fun main() {
                    println(emptyArray<String>().lastIndex)
                    println(arrayOf("a", "b").lastIndex)
                    println((-10.0).coerceIn(-2.5, 3.0))
                    println(1.5.coerceIn(-2.5, 3.0))
                    println(10.0.coerceIn(-2.5, 3.0))
                    println(Double.NaN.coerceIn(-2.5, 3.0).isNaN())
                    try {
                        println(1.0.coerceIn(3.0, -2.5))
                    } catch (failure: IllegalArgumentException) {
                        println("empty range")
                    }
                }
                """
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Main.kt", "-d", "precompiled.jar"], root: root)
            let consumer = root.appendingPathComponent("precompiled.jar")
            let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + stdlib.path, "MainKt"])
            #expect(run.stdout == "-1\n1\n-2.5\n1.5\n3.0\ntrue\nempty range\n")
        }
    }
}
#endif
