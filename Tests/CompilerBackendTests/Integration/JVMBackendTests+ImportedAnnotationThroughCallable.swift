#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func emptyJavaAnnotationVarargDefaultRemainsOptional() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            @Retention(RetentionPolicy.RUNTIME)
            public @interface Category { Class<?>[] value() default {}; }
            """.write(to: root.appendingPathComponent("Category.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Counts {
                public static int size(Class<?> type) {
                    return type.getAnnotation(Category.class).value().length;
                }
            }
            """.write(to: root.appendingPathComponent("Counts.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Category.java", "Counts.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Category
                            import fixture.Counts
                            @Category class Without
                            @Category(String::class) class With
                            fun main() {
                                println(Counts.size(Without::class.java))
                                println(Counts.size(With::class.java))
                            }
                            """,
                root: root,
                expected: "0\n1\n",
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

extension JVMBackendTests {
    @Test
    func importedExtensionReferencesCaptureTheirReceiver() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            fun String.decorate(suffix: String): String = this + suffix
            fun String.log(): String = this
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.decorate
            import api.log

            fun invokeOne(callback: (String) -> String) = callback("!")
            fun invokeTwo(callback: (String, String) -> String) = callback("unbound", "?")
            fun invokeUnit(callback: () -> Unit) = callback()
            fun main() {
                val receiver = "bound"
                println(invokeOne(receiver::decorate))
                println(invokeTwo(String::decorate))
                invokeUnit(receiver::log)
                println("adapted")
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "bound!\nunbound?\nadapted\n")
        }
    }
}
#endif
