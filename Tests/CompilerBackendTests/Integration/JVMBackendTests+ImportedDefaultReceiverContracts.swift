#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinExtensionDefaultsUseTheClassfileHelper() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let wideParameters = (0...32).map { "p\($0): Int = \($0)" }.joined(separator: ", ")
            let dependency = """
            package api
            fun String.describe(first: String = this, count: Int, last: String? = "!"): String =
                first + count + (last ?: "?")
            fun String.wide(\(wideParameters)): Int = length + p0 + p31 + p32
            class Style private constructor(val name: String) {
                companion object {
                    @JvmStatic fun of(name: String): Style = Style(name)
                }
            }
            fun Style.describe(first: String = name): String = first
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Style
            import api.describe
            import api.wide

            fun mark(value: String): String {
                println(value)
                return value
            }
            fun main() {
                println(mark("receiver").describe(last = mark("last"), count = 2))
                println("base".describe(count = 3))
                println("base".describe("explicit", 4, null))
                println("abc".wide(p32 = 4))
                println(Style.of("style").describe())
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "receiver\nlast\nreceiver2last\nbase3!\nexplicit4?\n38\nstyle\n")

            let (_, rejected, errors) = try m22Build(
                root: root,
                sources: [("Missing.kt", "import api.describe\nfun invalid() = \"base\".describe()")],
                name: "missing.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.message.contains("No value passed for parameter 'count'") })
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedExtensionsMatchTheExactFunctionCarrier() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package api
            interface Scope {
                fun String.align(action: (Int) -> Int): String
                fun String.align(value: Int): String
            }
            class TextScope : Scope {
                override fun String.align(action: (Int) -> Int): String = this + action(2)
                override fun String.align(value: Int): String = this + value
            }
            fun Scope.callback(): String = "x".align { it + 3 }
            fun Scope.scalar(): String = "y".align(4)
            """
            try provider.write(to: root.appendingPathComponent("Library.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Library.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import api.TextScope
            import api.callback
            import api.scalar
            fun main() {
                println(TextScope().callback())
                println(TextScope().scalar())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "x5\ny4\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importsKotlinReceiverLambdasAndDefaults() throws {
        try withWorkspace { root in
            try """
            package dependency

            class Settings { var enabled: Boolean = false }

            fun configure(block: Settings.() -> Unit): Boolean = Settings().apply(block).enabled

            interface Report {
                val enabled: Boolean

                companion object {
                    operator fun invoke(block: Settings.() -> Unit): Report {
                        val state = Settings().apply(block)
                        return object : Report { override val enabled = state.enabled }
                    }
                }
            }

            fun greeting(name: String = "world"): String = "Hello, $name"

            fun Settings.label(): String = if (enabled) "enabled" else "disabled"
            """.write(to: root.appendingPathComponent("Library.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Library.kt", "-d", "library.jar"], root: root)
            let library = root.appendingPathComponent("library.jar").path
            try assertJVMOutputInWorkspace(
                """
            import dependency.Report
            import dependency.Settings
            import dependency.configure
            import dependency.greeting
            import dependency.label

            fun main() {
                println(configure { enabled = true })
                println(Report { enabled = true }.enabled)
                println(greeting())
                println(Settings().label())
            }
            """,
                root: root,
                expected: "true\ntrue\nHello, world\ndisabled\n",
                classpath: [library],
                runtimeClasspath: m11Runtime().components(separatedBy: ":"),
                useJarLauncher: false
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinMembersInvokeDefaultHelpersWithDispatchReceivers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            class Style(val label: String) {
                fun describe(prefix: String = label, count: Int): String = prefix + count
                companion object {
                    @JvmStatic
                    @JvmOverloads
                    fun create(label: String, suffix: String = "!"): Style = Style(label + suffix)
                    fun named(prefix: String = "default", suffix: String): Style = Style(prefix + suffix)
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Style
            fun main() {
                println(Style("plain").describe(count = 3))
                println(Style.create(label = "static").describe(count = 2))
                println(Style.Companion.create("explicit", "?").describe("override", 4))
                println(Style.named(suffix = "!").describe(count = 1))
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "plain3\nstatic!2\noverride4\ndefault!1\n")

            let (_, rejected, errors) = try m22Build(
                root: root,
                sources: [("Missing.kt", "import api.Style\nfun invalid() = Style.named()")],
                name: "missing.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.message.contains("No value passed for parameter 'suffix'") })
        }
    }
}
#endif
