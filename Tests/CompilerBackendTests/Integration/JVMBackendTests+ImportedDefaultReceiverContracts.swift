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

    @Test
    func importedSuspendInterfaceDefaultsSelectActualPhysicalOwners() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let stdlib = try #require(runtime.first)
            let coroutines = URL(fileURLWithPath: stdlib).deletingLastPathComponent()
                .appendingPathComponent("kotlinx-coroutines-core-jvm.jar").path
            try #require(FileManager.default.fileExists(atPath: coroutines))
            let provider = """
                package actual
                interface Service {
                    suspend fun greetAfter(name: String = "hello", count: Int = 7): String
                    fun ordinary(value: Int = 3): Int = value
                }
                class Impl : Service {
                    override suspend fun greetAfter(name: String, count: Int): String = name + ":" + count
                }
                suspend fun scale(value: Int = 6, factor: Int = 7): Int = value * factor
                """
            let consumer = """
                package consumer
                import actual.Service
                import actual.scale
                suspend fun omitted(service: Service): String = service.greetAfter()
                suspend fun named(service: Service): String = service.greetAfter(count = 9)
                suspend fun explicit(service: Service): String = service.greetAfter("explicit", 2)
                fun ordinary(service: Service): Int = service.ordinary()
                suspend fun facade(): Int = scale(factor = 3)
                """
            let driver = """
                import actual.Impl
                import consumer.*
                import kotlinx.coroutines.runBlocking
                fun main() = runBlocking {
                    val service = Impl()
                    println(omitted(service))
                    println(named(service))
                    println(explicit(service))
                    println(ordinary(service))
                    println(facade())
                }
                """
            for (name, text) in [("Provider.kt", provider), ("Consumer.kt", consumer), ("Driver.kt", driver)] {
                try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let expected = "hello:7\nhello:9\nexplicit:2\n3\n18\n"
            let descriptor = "greetAfter$default:(Lactual/Service;Ljava/lang/String;ILkotlin/coroutines/Continuation;ILjava/lang/Object;)Ljava/lang/Object;"
            for providerMode in ["disable", "no-compatibility", "enable"] {
                let providerJar = root.appendingPathComponent(providerMode + "-suspend.jar")
                let compiled = try jvmTool("kotlinc", ["Provider.kt", "-jvm-default=" + providerMode, "-d", providerJar.path], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let cp = [providerJar.path] + runtime + [coroutines]
                let reference = root.appendingPathComponent(providerMode + "-suspend-reference.jar")
                let official = try jvmTool("kotlinc", ["Consumer.kt", "-cp", cp.joined(separator: ":"), "-d", reference.path], root: root)
                try #require(official.exitCode == 0, "\(official.stderr)")
                let driverJar = root.appendingPathComponent(providerMode + "-suspend-driver.jar")
                let driverCompiled = try jvmTool("kotlinc", ["Driver.kt", "-cp", ([reference.path] + cp).joined(separator: ":"), "-d", driverJar.path], root: root)
                try #require(driverCompiled.exitCode == 0, "\(driverCompiled.stderr)")
                let referenceRun = try java(["-Xverify:all", "-cp", ([reference.path, driverJar.path] + cp).joined(separator: ":"), "DriverKt"])
                try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
                #expect(referenceRun.stdout == expected)
                for mode: EmitMode in [.jvmClass, .jvmJar] {
                    let name = providerMode + (mode == .jvmClass ? "-suspend-classes" : "-suspend-app.jar")
                    let (app, exit, diagnostics) = try m22Build(root: root,
                        sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: cp)
                    try #require(exit == 0, "\(diagnostics.map(\.message))")
                    let appCP = ([app.path, driverJar.path] + cp).joined(separator: ":")
                    let run = try java(["-Xverify:all", "-cp", appCP, "DriverKt"])
                    #expect(run.exitCode == 0, "\(run.stderr)")
                    #expect(run.stdout == referenceRun.stdout)
                    #expect(run.stderr.isEmpty)
                    let bytecode = try jvmTool("javap", ["-classpath", appCP, "-c", "-p", "consumer.ConsumerKt"], root: root)
                    try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                    let owner = providerMode == "disable" ? "actual/Service$DefaultImpls" : "actual/Service"
                    #expect(bytecode.stdout.contains(owner + "." + descriptor))
                    #expect(bytecode.stdout.contains("actual/Service.greetAfter:(Ljava/lang/String;ILkotlin/coroutines/Continuation;)Ljava/lang/Object;"))
                }
            }

            // Removing the real legacy helper is a test-only physical classpath
            // negative, not a guessed or synthesized declaration.
            let missing = root.appendingPathComponent("missing-suspend-helper", isDirectory: true)
            try FileManager.default.createDirectory(at: missing, withIntermediateDirectories: true)
            let unpack = try jvmTool("jar", ["xf", root.appendingPathComponent("disable-suspend.jar").path], root: missing)
            try #require(unpack.exitCode == 0, "\(unpack.stderr)")
            try FileManager.default.removeItem(at: missing.appendingPathComponent("actual/Service$DefaultImpls.class"))
            let cp = [missing.path] + runtime + [coroutines]
            let (_, rejected, diagnostics) = try m22Build(root: root,
                sources: [("Missing.kt", "import actual.Service\nsuspend fun missing(service: Service) = service.greetAfter()")],
                name: "missing-suspend-default.jar", classpath: cp)
            #expect(rejected != 0)
            #expect(diagnostics.contains { $0.message.contains("Missing physical JVM interface suspend default method") })
            let (_, explicitExit, explicitDiagnostics) = try m22Build(root: root,
                sources: [("Explicit.kt", "import actual.Service\nsuspend fun explicit(service: Service) = service.greetAfter(\"ok\", 1)")],
                name: "explicit-suspend-default.jar", classpath: cp)
            #expect(explicitExit == 0, "\(explicitDiagnostics.map(\.message))")
        }
    }

}
#endif
