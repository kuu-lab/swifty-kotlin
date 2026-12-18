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
            let classes = root.appendingPathComponent("classes").path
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
    func importedContextCallEmitsValuesInDescriptorOrder() throws {
        try withWorkspace { root in
            let provider = """
            package fixture

            class Token(val value: String)
            context(token: Token, suffix: String)
            fun label(prefix: String): String = prefix + token.value + suffix
            inline fun <T, R> inContext(value: T, action: context(T) () -> R): R = action(value)
            """
            try provider.write(to: root.appendingPathComponent("ContextApi.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["ContextApi.kt", "-d", "provider.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let library = root.appendingPathComponent("provider.jar")
            let consumer = """
            import fixture.Token
            import fixture.inContext
            import fixture.label

            fun main() {
                inContext(">") {
                    inContext(Token("context")) {
                        println(label("<"))
                    }
                }
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", consumer)], name: "app.jar", classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let classpath = [app.path, library.path, try m11Runtime()].joined(separator: ":")
            let run = try java(["-cp", classpath, "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "<context>\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importsJavaFieldAnnotationDefaults() throws {
        try withWorkspace { root in
            try """
            package dependency;

            import java.lang.annotation.ElementType;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            import java.lang.annotation.Target;

            @Retention(RetentionPolicy.RUNTIME)
            @Target(ElementType.FIELD)
            public @interface Option {
                String[] names();
                Class<?> converter() default Object.class;
                boolean required() default false;
            }
            """.write(to: root.appendingPathComponent("Option.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Option.java"], root: root)
            let dependencies = root.appendingPathComponent("deps").path
            let result = try compile("""
            import dependency.Option

            class Options {
                @Option(names = ["--verbose", "-v"])
                var verbose: Boolean = false
            }
            """, root: root, mode: .jvmJar, classpath: [dependencies])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            try """
            import dependency.Option;

            public class ReadOptions {
                public static void main(String[] args) throws ReflectiveOperationException {
                    Option option = Options.class.getDeclaredField("verbose").getAnnotation(Option.class);
                    System.out.println(String.join(",", option.names()));
                    System.out.println(option.converter().getName());
                    System.out.println(option.required());
                }
            }
            """.write(to: root.appendingPathComponent("ReadOptions.java"), atomically: true, encoding: .utf8)
            let classpath = root.appendingPathComponent("hello.jar").path + ":" + dependencies
            _ = try jvmTool("javac", ["--release", "8", "-cp", classpath, "ReadOptions.java"], root: root)
            let execution = try java(["-cp", root.path + ":" + classpath, "ReadOptions"])
            #expect(execution.stdout == "--verbose,-v\njava.lang.Object\nfalse\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinMembersInvokeDefaultHelpersWithDispatchReceivers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            class Style(val label: String) {
                fun describe(prefix: String = label, count: Int): String = prefix + count
                companion object {
                    @JvmStatic
                    @JvmOverloads
                    fun create(label: String, suffix: String = "!"): Style = Style(label + suffix)
                    fun named(prefix: String = "default", suffix: String): Style = Style(prefix + suffix)
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Style
            fun main() {
                println(Style("plain").describe(count = 3))
                println(Style.create(label = "static").describe(count = 2))
                println(Style.Companion.create("explicit", "?").describe("override", 4))
                println(Style.named(suffix = "!").describe(count = 1))
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "plain3\nstatic!2\noverride4\ndefault!1\n")

            let (_, rejected, errors) = try m22Build(
                root: root,
                sources: [("Missing.kt", "import api.Style\nfun invalid() = Style.named()")],
                name: "missing.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.message.contains("No value passed for parameter 'suffix'") })
        }
    }
}
#endif
