#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaCollectionParameterAcceptsMutableOverride() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.util.List;
            public abstract class Listener {
                public abstract void update(List<String> values);
                public static void fire(Listener listener, List<String> values) { listener.update(values); }
            }
            """.write(to: root.appendingPathComponent("Listener.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Listener.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Listener
            class MutableListener : Listener() {
                override fun update(values: MutableList<String>) { values.add("callback") }
            }
            fun main() {
                val values = java.util.ArrayList<String>()
                values.add("first")
                Listener.fire(MutableListener(), values)
                println(values.size)
                println(values[1])
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [classes], expected: "2\ncallback\n")

            let rejected = """
            import fixture.Listener
            class Wrong : Listener() {
                override fun update(values: MutableList<Int>) {}
            }
            """
            let (_, status, errors) = try m22Build(root: root, sources: [("Wrong.kt", rejected)], name: "wrong.jar", classpath: [classes])
            #expect(status != 0)
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING" })
        }
    }
}
#endif
