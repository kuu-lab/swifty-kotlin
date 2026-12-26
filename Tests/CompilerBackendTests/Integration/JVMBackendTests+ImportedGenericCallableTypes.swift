#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kotlinClasspathKeepsGenericMemberCallbackTypes() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let library = """
            package fixture
            class Box<T>(val value: T)
            fun words(): Box<List<String>> = Box(listOf("item"))
            fun count(): Box<Int> = Box(5)
            object Combining {
                fun <A, B, R> run(a: Box<A>, b: Box<B>, transform: (A, B) -> R): Box<R> =
                    Box(transform(a.value, b.value))
            }
            """
            try library.write(to: root.appendingPathComponent("Combining.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["Combining.kt", "-jvm-target", "1.8", "-d", "dependency.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let dependency = root.appendingPathComponent("dependency.jar")
            let main = """
            import fixture.Combining
            import fixture.words
            import fixture.count
            fun main() {
                val result = Combining.run(words(), count()) { values, count ->
                    values.first() + count
                }
                println(result.value)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", main)], classpath: [dependency.path, stdlib.path], expected: "item5\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedGenericSuspendExtensionsPreserveReceiverAndResultTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            class Box<T>(val value: T)
            fun strings(): Box<String> = Box("value")
            fun numbers(): Box<Long> = Box(41L)
            suspend fun <T> Box<T>.read(): T = value
            suspend fun <T> Box<T>.missing(): T? = null
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import fixture.*
            import kotlin.coroutines.*

            class Done : Continuation<Unit> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
            }

            fun main() {
                val work: suspend () -> Unit = {
                    val text: String = strings().read()
                    println(text.length)
                    println(numbers().read() + 1L)
                    println(strings().missing() ?: "missing")
                }
                work.startCoroutine(Done())
            }
            """
            let classpath = [library.path, own.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "5\n42\nmissing\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedGenericCallbackOverridesPreserveSupertypeArguments() throws {
        let runtime = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            interface Key<T> {
                fun initial(): (() -> T?)?
                fun preload(): (suspend () -> T?)?
                fun recover(value: T): ((Throwable) -> T)?
            }

            class StringKey : Key<String> {
                override fun initial(): (() -> String?)? = { "initial" }
                override fun preload(): (suspend () -> String?)? = { "preloaded" }
                override fun recover(value: String): ((Throwable) -> String)? = { value }
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("provider.jar")
            let providerBuild = try jvmTool("kotlinc", ["Provider.kt", "-d", dependency.path], root: root)
            try #require(providerBuild.exitCode == 0, "\(providerBuild.stderr)")
            let source = """
            import fixture.Key
            import fixture.StringKey

            fun main() {
                val concrete = StringKey()
                val abstract: Key<String> = concrete
                println(concrete.initial()?.invoke())
                println(concrete.recover("recovered")?.invoke(IllegalStateException()))
                println(abstract.initial()?.invoke())
            }
            """
            let classpath = [dependency.path, runtime.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "initial\nrecovered\ninitial\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaClassTokenDeterminesImportedMethodResultType() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture;

            public final class Services {
                public interface Signal {}

                public static final class Alarm implements Signal {
                    public String ring() { return "ring"; }
                }

                public <T> T getService(Class<T> serviceType) {
                    return serviceType.cast(new Alarm());
                }

                public <T extends Signal> T castService(String value, Class<T> type) {
                    if (!value.equals("alarm")) throw new IllegalArgumentException();
                    return type.cast(new Alarm());
                }
            }
            """
            try provider.write(to: root.appendingPathComponent("Services.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "Services.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency.path, own.path]
            let source = """
            import fixture.Services
            fun main() {
                val services = Services()
                val alarm = services.getService(Services.Alarm::class.java)
                println(alarm.ring())
                println(services.castService("alarm", Services.Alarm::class.java).ring())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "ring\nring\n")
        }
    }
}
#endif
