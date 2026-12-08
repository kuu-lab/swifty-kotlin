#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func boxedJavaBeanPropertiesPreserveNullAndPhysicalDescriptors() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Binding {
                private Integer itemCount;
                public Integer getItemCount() { return itemCount; }
                public void setItemCount(Integer value) { itemCount = value; }
                public void setItemCount(int value) { throw new AssertionError("wrong descriptor"); }
            }
            """.write(to: root.appendingPathComponent("Binding.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Binding.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Binding
            fun main() {
                val binding = Binding()
                val before: Int? = binding.itemCount
                println(before)
                binding.itemCount = 12
                val count: Int = binding.itemCount
                println(count)
                binding.itemCount = null
                println(binding.itemCount == null)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "null\n12\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
