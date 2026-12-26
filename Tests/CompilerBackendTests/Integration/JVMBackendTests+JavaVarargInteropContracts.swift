#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaVarargSetterKeepsArrayGetterAvailable() throws {
        try withWorkspace { root in
            let source = """
                package dep;
                public class Widget {
                    private int[] values = new int[0];
                    public int[] getValues() { return values; }
                    public void setValues(int... values) { this.values = values; }
                    public static Child child() { return new Child(); }

                    public static class Child extends Widget {
                        @Override public int[] getValues() { return super.getValues(); }
                    }
                }
                """
            try source.write(to: root.appendingPathComponent("Widget.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Widget.java"], root: root)
            let dependencies = root.appendingPathComponent("deps").path
            let kotlin = """
                import dep.Widget

                fun main() {
                    val widget = Widget()
                    widget.setValues(41, 42)
                    println(widget.values[1])
                    val child = Widget.child()
                    child.setValues(43, 44)
                    println(child.values[0])
                }
                """
            let (exitCode, diagnostics) = try compile(kotlin, root: root, mode: .jvmClass, classpath: [dependencies])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let result = try java(["-cp", "\(classes):\(dependencies)", "HelloKt"])
            #expect(result.stdout == "42\n43\n")

            let assignment = """
                import dep.Widget
                fun main() {
                    Widget().values = intArrayOf(1)
                    Widget.child().values = intArrayOf(2)
                }
                """
            let (assignmentExit, assignmentDiagnostics) = try compile(
                assignment, root: root, mode: .jvmClass, classpath: [dependencies]
            )
            #expect(assignmentExit == 1)
            #expect(assignmentDiagnostics.filter { $0.severity == .error }.map(\.code) == [
                "KSWIFTK-SEMA-0014", "KSWIFTK-SEMA-0014",
            ])
        }
    }
}

extension JVMBackendTests {
    @Test
    func importsJavaAnnotationConstantsAsAnnotationArguments() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;

            @Retention(RetentionPolicy.RUNTIME)
            public @interface Entity {
                @Retention(RetentionPolicy.RUNTIME)
                @interface Key {
                    int CASCADE = 5;
                    int onDelete() default 1;
                }
                Key[] foreignKeys();
            }
            """.write(to: root.appendingPathComponent("Entity.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Entity.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Entity
            import fixture.Entity.Key.CASCADE

            @Entity(foreignKeys = [Entity.Key(onDelete = CASCADE), Entity.Key(onDelete = Entity.Key.CASCADE), Entity.Key()])
            class Subject
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [dependency]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            try """
            import fixture.Entity;
            public class Reader {
                public static void main(String[] args) throws Exception {
                    for (Entity.Key key : Class.forName("Subject").getAnnotation(Entity.class).foreignKeys()) {
                        System.out.println(key.onDelete());
                    }
                }
            }
            """.write(to: root.appendingPathComponent("Reader.java"), atomically: true, encoding: .utf8)
            let reader = try jvmTool("javac", ["-cp", dependency, "-d", dependency, "Reader.java"], root: root)
            try #require(reader.exitCode == 0, "\(reader.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + dependency, "Reader"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "5\n5\n1\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedJavaAnnotationArrayValueAcceptsVarargs() throws {
        try withWorkspace { root in
            let declaration = """
            package fixture;
            @java.lang.annotation.Retention(java.lang.annotation.RetentionPolicy.RUNTIME)
            public @interface Components {
                Class<?>[] value();
            }
            """
            try declaration.write(to: root.appendingPathComponent("Components.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency")
            let javac = try jvmTool("javac", ["-d", dependency.path, "Components.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Components
            @Components(String::class)
            class Single
            @Components(String::class, Long::class)
            class Multiple
            @Components(value = [String::class])
            class Named
            @Components
            class Empty
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [dependency.path])
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let consumer = """
            public final class ReadAnnotations {
                public static void main(String[] args) {
                    for (Class<?> type : new Class<?>[] { Single.class, Multiple.class, Named.class, Empty.class }) {
                        fixture.Components annotation = type.getAnnotation(fixture.Components.class);
                        System.out.println(annotation.value().length);
                    }
                }
            }
            """
            try consumer.write(to: root.appendingPathComponent("ReadAnnotations.java"), atomically: true, encoding: .utf8)
            let classpath = app.path + ":" + dependency.path
            let compiled = try jvmTool("javac", ["-cp", classpath, "ReadAnnotations.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let result = try java(["-cp", root.path + ":" + classpath, "ReadAnnotations"])
            #expect(result.stdout == "1\n2\n1\n0\n")
        }
    }
}
#endif
