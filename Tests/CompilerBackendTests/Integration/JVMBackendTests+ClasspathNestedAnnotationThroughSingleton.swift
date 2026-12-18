#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importsAnnotationNestedInClasspathAnnotation() throws {
        try withWorkspace { root in
            let dependency = """
            package fixture;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            public @interface DependencyGraph {
                @Retention(RetentionPolicy.RUNTIME)
                @interface Factory { String value(); }
            }
            """
            try dependency.write(to: root.appendingPathComponent("DependencyGraph.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "dependency", "DependencyGraph.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [root.appendingPathComponent("dependency").path]
            let source = """
            import fixture.DependencyGraph
            @DependencyGraph.Factory("factory")
            class Subject
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let reader = """
            import fixture.DependencyGraph;
            public class Reader {
                public static void main(String[] args) throws Exception {
                    System.out.println(Class.forName("Subject").getAnnotation(DependencyGraph.Factory.class).value());
                }
            }
            """
            try reader.write(to: root.appendingPathComponent("Reader.java"), atomically: true, encoding: .utf8)
            let runtime = ([app.path] + classpath).joined(separator: ":")
            let readerBuild = try jvmTool("javac", ["-cp", runtime, "-d", "dependency", "Reader.java"], root: root)
            try #require(readerBuild.exitCode == 0, "\(readerBuild.stderr)")
            let run = try java(["-Xverify:all", "-cp", runtime, "Reader"])
            #expect(run.exitCode == 0)
            #expect(run.stdout == "factory\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedNestedSingletonWithExternalSealedSibling() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            sealed interface SizeMode {
                data object Exact : SizeMode
                data class Responsive(val width: Int) : SizeMode
            }
            class Outside { class Preview : SizeMode }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.SizeMode
            class Widget { val sizeMode: SizeMode = SizeMode.Exact }
            fun main() {
                println(Widget().sizeMode === fixture.SizeMode.Exact)
                println(SizeMode.Responsive(24).width)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "true\n24\n")
        }
    }
}
#endif
