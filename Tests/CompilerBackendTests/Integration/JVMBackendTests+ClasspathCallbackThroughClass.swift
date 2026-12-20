#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
