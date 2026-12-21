#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaPackageMembersKeepJvmPackageAccess() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Counter {
                int value;
                int increment(int step) { return value += step; }
            }
            """.write(to: root.appendingPathComponent("Counter.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Counter.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let samePackage = """
            package fixture
            fun main() {
                val counter = Counter()
                counter.value = 3
                println(counter.increment(2))
                println(counter.value)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", samePackage)], classpath: [classes], mainClass: "fixture.MainKt", expected: "5\n5\n")
            let (_, invalid, _) = try m22Build(
                root: root,
                sources: [
                    ("Marker.kt", "package fixture\nclass Marker"),
                    ("Wrong.kt", "package consumer\nimport fixture.Counter\nfun main() { Counter().increment(1) }"),
                ],
                name: "wrong.jar", classpath: [classes]
            )
            #expect(invalid != 0)
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaArrayEntriesCanBeNullWhenPassedBackToJava() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Drawables {
                public String[] getSlots() { return new String[] { "left", null }; }
                public void replace(String left, String right) {
                    System.out.println(left + ":" + right);
                }
            }
            """.write(to: root.appendingPathComponent("Drawables.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Drawables.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Drawables
            fun main() {
                val drawables = Drawables()
                val slots = drawables.slots
                drawables.replace(slots[0], slots[1])
                val method = drawables.getSlots()
                println(method[1] == null)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "left:null\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
