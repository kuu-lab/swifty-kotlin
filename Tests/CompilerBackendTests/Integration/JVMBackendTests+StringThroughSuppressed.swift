#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringToByteArrayWithCharsetResolvesAndRunsOnJvm() throws {
        let runtime = try m11Runtime()
        let source = """
        import kotlin.text.Charsets

        fun main() {
            println("é".toByteArray(Charsets.UTF_8).contentToString())
            println("é".toByteArray(Charsets.ISO_8859_1).contentToString())
        }
        """
        try assertJVMOutput(source, expected: "[-61, -87]\n[-23]\n", classpath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }

    @Test
    func stringToByteArrayCharsetFunctionReferenceRunsWithBundledStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import java.nio.charset.Charset
            import kotlin.text.Charsets

            fun main() {
                val encode: (String, Charset) -> ByteArray = String::toByteArray
                println(encode("é", Charsets.UTF_8).contentToString())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [library.path], expected: "[-61, -87]\n", expectEmptyStderr: true)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func superGetOrDefaultUsesClassAndInterfaceDispatch(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try assertJVM("""
        open class BaseMap : MutableMap<String, String> by mutableMapOf()
        class ChildMap : BaseMap() {
            fun lookupFromClass(): String = super.getOrDefault("missing", "class fallback")
        }
        open class QualifiedBaseMap(backing: MutableMap<String, String>) : MutableMap<String, String> by backing
        class QualifiedChildMap : QualifiedBaseMap(mutableMapOf()), MutableMap<String, String> by mutableMapOf() {
            fun lookupFromInterface(): String = super<MutableMap>.getOrDefault("missing", "interface fallback")
        }

        fun main() {
            println(ChildMap().lookupFromClass())
            println(QualifiedChildMap().lookupFromInterface())
        }
        """, "class fallback\ninterface fallback\n", mode: mode, classpath: runtime.components(separatedBy: ":"))
    }
}

extension JVMBackendTests {
    @Test
    func suppressWildcardsOnTypeArgumentKeepsControlVariance() throws {
        try withWorkspace { root in
            let source = """
            package fixture
            class Provider<T>
            class Consumer(val values: Map<Class<out CharSequence>, @JvmSuppressWildcards Provider<CharSequence>>)
            fun suppressed(values: List<@JvmSuppressWildcards CharSequence>): Int = values.size
            fun ordinary(values: List<CharSequence>): Int = values.size
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let owner = try jvmTool("javap", ["-classpath", app.path, "fixture.MainKt", "fixture.Consumer"], root: root)
            #expect(owner.stdout.contains("suppressed(java.util.List<java.lang.CharSequence>)"))
            #expect(owner.stdout.contains("ordinary(java.util.List<? extends java.lang.CharSequence>)"))
            #expect(owner.stdout.contains("fixture.Consumer(java.util.Map<java.lang.Class<? extends java.lang.CharSequence>, fixture.Provider<java.lang.CharSequence>>)"))
        }
    }
}

extension JVMBackendTests {
    @Test
    func suppressedExceptionsABIHandlesSelfAndPreservesOrder() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                val error = IllegalStateException("primary")
                println(error.suppressedExceptions.size)
                error.addSuppressed(error)
                error.addSuppressed(IllegalStateException("first"))
                error.addSuppressed(IllegalArgumentException("second"))
                println(error.suppressedExceptions.joinToString(",") { it.message ?: "" })
            }
            """
            try source.write(to: root.appendingPathComponent("SuppressedProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["SuppressedProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", app.path + ":" + official, "SuppressedProbeKt"])
            let candidate = try java(["-Xverify:all", "-cp", app.path + ":" + own.path, "SuppressedProbeKt"])
            #expect(candidate.stdout == reference.stdout)
        }
    }
}
#endif
