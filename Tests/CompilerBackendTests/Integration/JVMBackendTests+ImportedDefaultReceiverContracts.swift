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
extension JVMBackendTests {
    @Test
    func importedInterfaceDefaultsSelectActualLegacyAndModernHelperOwners() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let provider = """
                package actual
                interface Service {
                    fun greet(name: String = "hello"): String
                    fun number(value: Int = 7): Int = value
                    fun required(value: Int): Int
                }
                class Impl : Service {
                    override fun greet(name: String): String = name
                    override fun required(value: Int): Int = value
                }
                """
            let consumer = """
                import actual.Service
                import actual.Impl
                fun main() {
                    val service: Service = Impl()
                    println(service.greet())
                    println(service.greet("explicit"))
                    println(service.number())
                    println(service.required(11))
                }
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let expected = "hello\nexplicit\n7\n11\n"
            let descriptor = "greet$default:(Lactual/Service;Ljava/lang/String;ILjava/lang/Object;)Ljava/lang/String;"
            for providerMode in ["disable", "no-compatibility", "enable"] {
                let providerJar = root.appendingPathComponent(providerMode + ".jar")
                let compiled = try jvmTool("kotlinc", ["Provider.kt", "-jvm-default=" + providerMode, "-d", providerJar.path], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let classpath = [providerJar.path] + runtime
                let cp = classpath.joined(separator: ":")
                let reference = root.appendingPathComponent(providerMode + "-reference.jar")
                let oracle = try jvmTool("kotlinc", ["Consumer.kt", "-cp", cp, "-d", reference.path], root: root)
                try #require(oracle.exitCode == 0, "\(oracle.stderr)")
                let referenceRun = try java(["-Xverify:all", "-cp", reference.path + ":" + cp, "ConsumerKt"])
                try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
                #expect(referenceRun.stdout == expected)
                for mode: EmitMode in [.jvmClass, .jvmJar] {
                    let name = providerMode + (mode == .jvmClass ? "-classes" : "-app.jar")
                    let (app, exit, diagnostics) = try m22Build(root: root,
                        sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                    try #require(exit == 0, "\(diagnostics.map(\.message))")
                    let appCP = app.path + ":" + cp
                    let run = try java(["-Xverify:all", "-cp", appCP, "ConsumerKt"])
                    #expect(run.exitCode == 0, "\(run.stderr)")
                    #expect(run.stdout == referenceRun.stdout)
                    #expect(run.stderr.isEmpty)
                    let bytecode = try jvmTool("javap", ["-classpath", appCP, "-c", "-p", "ConsumerKt"], root: root)
                    try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                    let owner = providerMode == "disable" ? "actual/Service$DefaultImpls" : "actual/Service"
                    #expect(bytecode.stdout.contains(owner + "." + descriptor))
                    #expect(bytecode.stdout.contains("actual/Service.greet:(Ljava/lang/String;)Ljava/lang/String;"))
                }
                let (_, rejected, _) = try m22Build(root: root,
                    sources: [("Required.kt", "import actual.Service\nfun bad(service: Service) = service.required()")],
                    name: providerMode + "-required.jar", classpath: classpath)
                #expect(rejected != 0)
            }

            // Preserve the actual declaring interface from the legacy jar, but
            // first omit its physical helper, then substitute a different
            // real Kotlin helper with the same nested owner and wrong descriptor.
            let legacy = root.appendingPathComponent("disable.jar")
            let missing = root.appendingPathComponent("missing", isDirectory: true)
            try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
            let extract = try jvmTool("jar", ["xf", legacy.path], root: missing)
            try #require(extract.exitCode == 0, "\(extract.stderr)")
            let helperPath = "actual/Service$DefaultImpls.class"
            try FileManager.default.removeItem(at: missing.appendingPathComponent(helperPath))
            let omitted = "import actual.Service\nfun missing(service: Service) = service.greet()"
            let explicit = "import actual.Service\nimport actual.Impl\nfun main() { val value: Service = Impl(); println(value.greet(\"explicit\")) }"
            func checkRejected(_ name: String) throws {
                let cp = [missing.path] + runtime
                let (_, rejected, diagnostics) = try m22Build(root: root, sources: [("Missing.kt", omitted)],
                    name: name + "-bad.jar", classpath: cp)
                #expect(rejected != 0)
                #expect(diagnostics.contains { $0.message.contains("Missing physical JVM interface default method") })
                let (app, exit, explicitDiagnostics) = try m22Build(root: root,
                    sources: [("Explicit.kt", explicit)], name: name + "-explicit.jar", classpath: cp)
                try #require(exit == 0, "\(explicitDiagnostics.map(\.message))")
                let run = try java(["-Xverify:all", "-cp", ([app.path] + cp).joined(separator: ":"), "ExplicitKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == "explicit\n")
            }
            try checkRejected("missing")
            let wrongSource = """
                package actual
                interface Service { fun greet(number: Int = 5): Int }
                """
            try wrongSource.write(to: root.appendingPathComponent("Wrong.kt"), atomically: true, encoding: .utf8)
            let wrongJar = root.appendingPathComponent("wrong.jar")
            let wrong = try jvmTool("kotlinc", ["Wrong.kt", "-jvm-default=disable", "-d", wrongJar.path], root: root)
            try #require(wrong.exitCode == 0, "\(wrong.stderr)")
            let substitute = try jvmTool("jar", ["xf", wrongJar.path, helperPath], root: missing)
            try #require(substitute.exitCode == 0, "\(substitute.stderr)")
            try checkRejected("wrong")

            // A Java top-level binary namesake can carry the exact spelling
            // and descriptor without being the Kotlin nested helper.
            try FileManager.default.removeItem(at: missing.appendingPathComponent(helperPath))
            let namesakePath = root.appendingPathComponent("Service$DefaultImpls.java")
            try """
                package actual;
                public final class Service$DefaultImpls {
                    public static String greet$default(Service owner, String value, int mask, Object marker) {
                        return value;
                    }
                }
                """.write(to: namesakePath, atomically: true, encoding: .utf8)
            let namesake = try jvmTool("javac", ["-cp", ([missing.path] + runtime).joined(separator: ":"),
                "-d", missing.path, namesakePath.path], root: root)
            try #require(namesake.exitCode == 0, "\(namesake.stderr)")
            try checkRejected("namesake")
        }
    }
}
#endif
