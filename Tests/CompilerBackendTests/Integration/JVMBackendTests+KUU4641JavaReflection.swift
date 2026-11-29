#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4641JavaGenericSupertypesMatchKotlinReflection() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Items<T> extends java.util.List<T> {}
            """.write(to: root.appendingPathComponent("Items.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class Strings extends java.util.AbstractList<String> implements Items<String> {
                public int size() { return 1; }
                public String get(int index) { return "ok"; }
            }
            """.write(to: root.appendingPathComponent("Strings.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes.path, "Items.java", "Strings.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")

            let source = """
            import fixture.Items
            import fixture.Strings
            import kotlin.reflect.KClass

            fun main() {
                println(Strings::class.supertypes.map { it.toString() })
                println(Items::class.supertypes.map { it.toString() })
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar, classpath: [classes.path])
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let classpath = app + ":" + classes.path
            let official = try java(["-cp", classpath + ":" + (try m11Runtime()), "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout.contains("String"))
            #expect(official.stdout.contains("T"))
            #expect(official.stdout.contains("kotlin.Any"))

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", classpath + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            func normalized(_ output: String) -> String {
                output.replacingOccurrences(of: "!", with: "")
                    .replacingOccurrences(of: "kotlin.collections.MutableList", with: "kotlin.collections.List")
            }
            #expect(normalized(own.stdout) == normalized(official.stdout))
            #expect(own.stderr.isEmpty)
        }
    }
}
#endif
