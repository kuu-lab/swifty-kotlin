#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmFileTemporaryLifecycleReachesOrdinaryJdkMethods(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import java.io.File
            import java.io.IOException

            fun main(args: Array<String>) {
                val directory = File(args[0])
                val file = File.createTempFile("scope", ".txt", directory)
                try {
                    println(file.isFile())
                    println(file.getName().startsWith("scope"))
                    println(file.getName().endsWith(".txt"))
                    println(file.getParentFile()!!.getCanonicalPath() == directory.getCanonicalPath())
                    try {
                        File.createTempFile("ab", null, directory).delete()
                        println(false)
                    } catch (e: IllegalArgumentException) {
                        println(true)
                    }
                    try {
                        File.createTempFile("scope", null, file).delete()
                        println(false)
                    } catch (e: IOException) {
                        println(true)
                    }
                } finally {
                    println(file.delete())
                }
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes", mode: mode,
                classpath: runtime.components(separatedBy: ":")
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + runtime, "MainKt", root.path])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == String(repeating: "true\n", count: 7))
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func jvmFileParentConstructorAndDirectoryMembersReachTheJdk() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import java.io.File

            fun main(args: Array<String>) {
                val folder = File(File(args[0]), "nested")
                println(folder.mkdirs())
                println(folder.absolutePath.endsWith("nested"))
                val noParent = File(null as File?, "relative")
                println(noParent.path)
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "MainKt", root.path])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "true\ntrue\nrelative\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaAnnotationCanDefaultToPackagePrivateClass() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            class DefaultTarget {}
            @Retention(RetentionPolicy.RUNTIME)
            public @interface Config {
                Class<?> target() default DefaultTarget.class;
            }
            """.write(to: root.appendingPathComponent("Config.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Inspector {
                public static String target(Class<?> type) {
                    return type.getAnnotation(Config.class).target().getName();
                }
            }
            """.write(to: root.appendingPathComponent("Inspector.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Config.java", "Inspector.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Config
                            import fixture.Inspector
                            @Config class Defaulted
                            @Config(target = String::class) class Explicit
                            fun main() {
                                println(Inspector.target(Defaulted::class.java))
                                println(Inspector.target(Explicit::class.java))
                            }
                            """,
                root: root,
                expected: "fixture.DefaultTarget\njava.lang.String\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}
#endif
