#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inheritedJavaConstantsFollowInterfaceLookup() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public final class Contracts {
                public interface Left { String UNIQUE = "calendar"; String CLASH = "left"; }
                public interface Right { String CLASH = "right"; }
                public interface Sub extends Left {}
                public static final class Events implements Sub, Right { public static final String OWN = "owned"; }
                public static final class Shadow implements Left { public static final String UNIQUE = "shadow"; }
            }
            """.write(to: root.appendingPathComponent("Contracts.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency, "Contracts.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Contracts.Events
            import fixture.Contracts.Shadow
            fun main() {
                println(Events.UNIQUE)
                println(Events.OWN)
                println(Shadow.UNIQUE)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "calendar\nowned\nshadow\n")

            let rejected = """
            import fixture.Contracts.Events
            fun bad() = Events.CLASH
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Bad.kt", rejected)], name: "bad.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmInlineGenericResultBoxesUnit() throws {
        let library = try ownStdlibLibrary()
        let source = """
        fun record() { println("recorded") }

        fun main() {
            val result: Result<Unit> = runCatching { record() }
            println(result.getOrThrow() == Unit)
            println(runCatching { 42 }.getOrThrow())
        }
        """
        try assertJVMOutput(source, expected: "recorded\ntrue\n42\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func inputStreamMembersUseJDKByteArrayDescriptors() throws {
        try withWorkspace { root in
            let classes = root.appendingPathComponent("classes").path
            let main = """
            fun readAsset(stream: java.io.InputStream) {
                val bytes = ByteArray(stream.available())
                println(stream.read())
                println(stream.read(bytes, 1, 1))
                println(stream.read(bytes))
                println(bytes[0])
                println(bytes[1])
                stream.close()
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", main)], name: "app.jar")
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            try """
            import java.io.ByteArrayInputStream;
            public class Reader {
                public static void main(String[] args) {
                    MainKt.readAsset(new ByteArrayInputStream(new byte[] { 65, 66, 67 }));
                }
            }
            """.write(to: root.appendingPathComponent("Reader.java"), atomically: true, encoding: .utf8)
            let reader = try jvmTool("javac", ["-cp", app.path, "-d", classes, "Reader.java"], root: root)
            try #require(reader.exitCode == 0, "\(reader.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + classes, "Reader"])
            #expect(run.stdout == "65\n1\n1\n67\n66\n")
        }
    }
}
#endif
