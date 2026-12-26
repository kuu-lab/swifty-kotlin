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

extension JVMBackendTests {
    @Test
    func importedCoroutineScopeReusesTheResidualNominal() throws {
        try withWorkspace { root in
            try """
            package kotlinx.coroutines;
            public interface CoroutineScope {
                String marker();
                static CoroutineScope sample() { return () -> "scope"; }
            }
            """.write(to: root.appendingPathComponent("CoroutineScope.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "CoroutineScope.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import kotlinx.coroutines.CoroutineScope
            fun main() {
                val scope: CoroutineScope = CoroutineScope.sample()
                println(scope.marker())
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "scope\n", moduleName: "M22", inputName: "Main.kt", classpath: [dependency.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathContextFunctionsReceiveLexicalContextValues() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            class Token(val value: String)
            context(token: Token)
            fun read(): String = token.value
            context(token: Token)
            fun String.appendToken(): String = this + token.value
            inline fun <A, R> inContext(value: A, action: context(A) () -> R): R = action(value)
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Token
            import api.read
            import api.appendToken
            import api.inContext
            fun main() {
                val result = inContext(Token("outer")) {
                    println(read())
                    val nested = inContext(Token("inner")) { "seen ".appendToken() }
                    println(nested)
                    read()
                }
                println(result)
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "outer\nseen inner\nouter\n")

            let compose = try composeJVMFixture(root, stdlib: stdlib)
            let screen = """
            import androidx.compose.runtime.Composable
            import androidx.compose.runtime.currentComposer
            import api.Token
            import api.inContext
            import api.read
            import fixture.Bridge
            @Composable private fun Leaf(length: Int) { Bridge.record(currentComposer, length) }
            @Composable fun Root() {
                inContext(Token("context")) { Leaf(read().length) }
            }
            """
            let (composeApp, composeExit, composeDiagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", screen)], name: "screen.jar", classpath: [compose.path] + classpath
            )
            try #require(composeExit == 0, "\(composeDiagnostics.map(\.message))")
            let runner = """
            public final class ContextRunner {
                public static void main(String[] args) {
                    ScreenKt.Root(fixture.Bridge.COMPOSER, 0);
                    fixture.Bridge.checkClosed(3);
                }
            }
            """
            try runner.write(to: root.appendingPathComponent("ContextRunner.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([composeApp.path, compose.path] + classpath).joined(separator: ":")
            let driver = try jvmTool("javac", ["-cp", runClasspath, "-d", ".", "ContextRunner.java"], root: root)
            try #require(driver.exitCode == 0, "\(driver.stderr)")
            let rendered = try java(["-Xverify:all", "-cp", root.path + ":" + runClasspath, "ContextRunner"])
            #expect(rendered.stdout == "7\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedWithContextUsesSuspendReceiverCallback() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package kotlinx.coroutines
            import kotlin.coroutines.CoroutineContext
            interface CoroutineScope { val coroutineContext: CoroutineContext }
            suspend fun <T> withContext(context: CoroutineContext, block: suspend CoroutineScope.() -> T): T =
                block(object : CoroutineScope { override val coroutineContext = context })
            """
            try provider.write(to: root.appendingPathComponent("Builders.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Builders.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import kotlinx.coroutines.withContext
            import kotlin.coroutines.EmptyCoroutineContext
            suspend fun main() {
                val result: String = withContext(EmptyCoroutineContext) {
                    if (coroutineContext === EmptyCoroutineContext) "same context" else "wrong context"
                }
                println(result)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "same context\n")
        }
    }

    @Test
    func importedMultifileWithContextKeepsFunctionTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let scopePart = """
            @file:JvmMultifileClass
            @file:JvmName("BuildersKt")
            package kotlinx.coroutines
            import kotlin.coroutines.CoroutineContext
            interface CoroutineScope { val coroutineContext: CoroutineContext }
            """
            let functionsPart = """
            @file:JvmMultifileClass
            @file:JvmName("BuildersKt")
            package kotlinx.coroutines
            import kotlin.coroutines.CoroutineContext
            suspend fun <T> withContext(context: CoroutineContext, block: suspend CoroutineScope.() -> T): T =
                block(object : CoroutineScope { override val coroutineContext = context })
            suspend fun <T> CoroutineScope.withCtx(block: suspend CoroutineScope.() -> T): T = block(this)
            """
            try scopePart.write(to: root.appendingPathComponent("Builders.kt"), atomically: true, encoding: .utf8)
            try functionsPart.write(to: root.appendingPathComponent("Builders.common.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Builders.kt", "Builders.common.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import kotlinx.coroutines.CoroutineScope
            import kotlinx.coroutines.withContext
            import kotlinx.coroutines.withCtx
            import kotlin.coroutines.CoroutineContext
            import kotlin.coroutines.EmptyCoroutineContext

            class MyScope(override val coroutineContext: CoroutineContext) : CoroutineScope

            suspend fun main() {
                val scope = MyScope(EmptyCoroutineContext)
                val topLevel: String = withContext(EmptyCoroutineContext) {
                    if (coroutineContext === EmptyCoroutineContext) "context-ok" else "wrong context"
                }
                val extension: Int = scope.withCtx {
                    if (coroutineContext === EmptyCoroutineContext) 42 else 0
                }
                println(topLevel)
                println(extension)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "context-ok\n42\n")
        }
    }
}
#endif
