#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importsExternalExtensionWithFunctionTypeReceiver() throws {
        try withWorkspace { root in
            let providerSource = """
            package dep

            fun ((Int) -> Int).applyTo(value: Int): Int = this(value)
            fun Map<String, (Int) -> Int>.applyMapped(key: String, transform: (Int) -> Int): Int =
                transform(getValue(key)(40))
            """
            let provider = root.appendingPathComponent("Provider.kt")
            let dependency = root.appendingPathComponent("provider.jar")
            try providerSource.write(to: provider, atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)

            let consumer = """
            import dep.applyTo

            fun main() {
                val addOne: (Int) -> Int = { it + 1 }
                println(addOne.applyTo(41))
            }
            """
            let result = try compile(consumer, root: root, mode: .jvmJar, classpath: [dependency.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let runtime = try m11Runtime()
            let candidate = root.appendingPathComponent("hello.jar").path
            let actual = try java(["-cp", "\(candidate):\(dependency.path):\(runtime)", "HelloKt"])
            #expect(actual.stdout == "42\n")
            #expect(actual.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func genericClassLiteralAnnotationDefaultIsImportedWithoutTypeArguments() throws {
        try withWorkspace { root in
            let sources = [
                "Strategy.java": "package dep; public interface Strategy<T> {}",
                "Marker.java": """
                package dep;
                import java.lang.annotation.*;
                @Retention(RetentionPolicy.RUNTIME)
                public @interface Marker { Class<? extends Strategy> with() default Strategy.class; }
                """,
            ]
            for (name, contents) in sources {
                try contents.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let classes = root.appendingPathComponent("deps")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "deps", "Strategy.java", "Marker.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
                import dep.Marker

                @Marker
                class Annotated

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [classes.path])
            #expect(exitCode == 0, "\(diagnostics.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledGenericCoerceAtLeastUsesComparable() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            class Rank(val order: Int) : Comparable<Rank> {
                override fun compareTo(other: Rank): Int = order.compareTo(other.order)
            }

            fun main() {
                val low = Rank(1)
                val high = Rank(4)
                val equal = Rank(4)
                println(low.coerceAtLeast(high) === high)
                println(high.coerceAtLeast(low) === high)
                println(high.coerceAtLeast(equal) === high)
                println("b".coerceAtLeast("c"))
                println(2.coerceAtLeast(5))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "true\ntrue\ntrue\nc\n5\n")
        }
    }
}
#endif
