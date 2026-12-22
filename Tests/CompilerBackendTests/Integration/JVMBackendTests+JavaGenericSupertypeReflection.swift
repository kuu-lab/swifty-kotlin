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
            try """
            package fixture;
            public class Base<T> {}
            """.write(to: root.appendingPathComponent("Base.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class NestedChild extends Base<java.util.List<? extends java.util.List<String>>> {}
            """.write(to: root.appendingPathComponent("NestedChild.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class VariableChild<T extends java.util.List<String>> extends Base<java.util.List<? extends T>> {}
            """.write(to: root.appendingPathComponent("VariableChild.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes.path, "Items.java", "Strings.java", "Base.java", "NestedChild.java", "VariableChild.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")

            let source = """
            import fixture.Items
            import fixture.NestedChild
            import fixture.Strings
            import fixture.VariableChild
            import kotlin.reflect.KClass

            fun main() {
                println(Strings::class.supertypes.map { it.toString() })
                println(Items::class.supertypes.map { it.toString() })
                println(NestedChild::class.supertypes.single())
                println(VariableChild::class.supertypes.single())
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
                    .replacingOccurrences(of: "kotlin.collections.(Mutable)List", with: "kotlin.collections.List")
                    .replacingOccurrences(of: "kotlin.collections.MutableList", with: "kotlin.collections.List")
            }
            #expect(normalized(own.stdout) == normalized(official.stdout))
            #expect(own.stderr.isEmpty)
        }
    }
}
#endif
