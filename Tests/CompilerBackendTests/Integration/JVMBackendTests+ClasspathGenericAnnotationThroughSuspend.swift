#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedAnnotationDefaultsNameGenericClassesWithoutStarArguments() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            import kotlin.reflect.KClass

            interface Codec<T>

            annotation class Kind<T>

            annotation class Marked(
                val codec: KClass<*> = Codec::class,
                val kind: Kind<*> = Kind<Nothing>(),
            )

            fun describe(): String = "marked"
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Marked
            import fixture.describe

            @Marked
            class Local

            fun main() {
                println(describe())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "marked\n")
        }
    }
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedGenericAnnotationBindersPreserveDefaultsAndBounds(mode: EmitMode) throws {
        try withWorkspace { root in
            let provider = """
                package fixture
                import kotlin.reflect.KClass
                interface Codec<T>
                annotation class Kind<T>
                annotation class Bounded<T : CharSequence>
                class Outer { annotation class Nested<T> }
                annotation class Marked(
                    val codec: KClass<*> = Codec::class,
                    val kind: Kind<*> = Kind<Nothing>(),
                    val nested: Outer.Nested<*> = Outer.Nested<Nothing>(),
                )
                annotation class Inner(val name: String = "ordinary")
                annotation class Plain(val inner: Inner = Inner())
                fun describe(): String = "marked"
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let index = try JVMClasspathIndex.load([library.path])
            for owner in ["fixture/Kind", "fixture/Bounded", "fixture/Outer$Nested"] {
                let annotation = try #require(index.classes[owner])
                #expect(annotation.classTypeParameterNames == ["T"])
                #expect(index.kotlinMetadata(annotation)?.typeParameters.map(\.name) == ["T"])
            }
            let javaAnnotation = """
                package fixture;
                import java.lang.annotation.*;
                @Retention(RetentionPolicy.RUNTIME)
                public @interface JavaPlain { String value() default "java"; }
                """
            try javaAnnotation.write(to: root.appendingPathComponent("JavaPlain.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["--release", "8", "-d", "java-classes", "JavaPlain.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let runtime = try m11Runtime().components(separatedBy: ":")
            let classpath = [library.path, root.appendingPathComponent("java-classes").path] + runtime
            let source = """
                import fixture.*
                @Marked @Plain @JavaPlain class Local
                @Kind<String> @Bounded<String> @Outer.Nested<Int> class Typed
                fun main() { println(describe()) }
                """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Consumer.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode, classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let executionClasspath = ([app.path] + classpath).joined(separator: ":")
            let run = try java(["-Xverify:all", "-cp", executionClasspath, "ConsumerKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "marked\n")
            let reflection = """
                import java.lang.annotation.*;
                public final class AnnotationReflection {
                    public static void main(String[] args) throws Exception {
                        Class<?> local = Class.forName("Local");
                        for (Annotation a : local.getDeclaredAnnotations()) {
                            Class<?> type = a.annotationType();
                            if (type.getName().equals("fixture.Marked")) {
                                if (!type.getMethod("codec").invoke(a).equals(Class.forName("fixture.Codec")))
                                    throw new AssertionError("class literal default");
                                for (String name : new String[]{"kind", "nested"}) {
                                    Annotation value = (Annotation) type.getMethod(name).invoke(a);
                                    String expected = name.equals("kind") ? "fixture.Kind" : "fixture.Outer$Nested";
                                    if (!value.annotationType().getName().equals(expected))
                                        throw new AssertionError(name);
                                }
                                System.out.println("marked");
                            } else if (type.getName().equals("fixture.Plain")) {
                                Annotation inner = (Annotation) type.getMethod("inner").invoke(a);
                                if (!inner.annotationType().getMethod("name").invoke(inner).equals("ordinary"))
                                    throw new AssertionError("plain");
                                System.out.println("plain");
                            } else if (type.getName().equals("fixture.JavaPlain")) {
                                if (!type.getMethod("value").invoke(a).equals("java"))
                                    throw new AssertionError("java");
                                System.out.println("java");
                            }
                        }
                        if (!Class.forName("fixture.Bounded").getTypeParameters()[0].getBounds()[0].equals(CharSequence.class))
                            throw new AssertionError("bound");
                    }
                }
                """
            try reflection.write(to: root.appendingPathComponent("AnnotationReflection.java"), atomically: true, encoding: .utf8)
            let driver = try jvmTool("javac", ["--release", "8", "-d", "driver", "AnnotationReflection.java"], root: root)
            try #require(driver.exitCode == 0, "\(driver.stderr)")
            let reflected = try java(["-Xverify:all", "-cp", executionClasspath + ":" + root.appendingPathComponent("driver").path,
                "AnnotationReflection"])
            #expect(reflected.exitCode == 0, "\(reflected.stderr)")
            #expect(Set(reflected.stdout.split(separator: "\n")) == Set(["marked", "plain", "java"]))
            #expect(reflected.stderr.isEmpty)

            for (name, invalid) in [
                ("arity", "import fixture.Kind\n@Kind<String, Int> class Invalid"),
                ("bound", "import fixture.Bounded\n@Bounded<Int> class Invalid")
            ] {
                let (_, status, errors) = try m22Build(root: root, sources: [("Invalid.kt", invalid)],
                    name: name + ".jar", classpath: classpath)
                #expect(status != 0)
                #expect(errors.contains { $0.severity == .error })
            }

            // A generic signature alone is not authority for source annotation
            // binders. Keep the physical class and remove its Kotlin metadata
            // identity; likewise reject an inconsistent physical binder name.
            let malformed = root.appendingPathComponent("malformed", isDirectory: true)
            try FileManager.default.createDirectory(at: malformed, withIntermediateDirectories: true)
            let unpack = try jvmTool("jar", ["xf", library.path], root: malformed)
            try #require(unpack.exitCode == 0, "\(unpack.stderr)")
            let kindFile = malformed.appendingPathComponent("fixture/Kind.class")
            let original = try Data(contentsOf: kindFile)
            for (name, old, replacement) in [
                ("missing-metadata", "Lkotlin/Metadata;", "Lunknown/Metadat;"),
                ("mismatched-binder", "<T:Ljava/lang/Object;>", "<U:Ljava/lang/Object;>")
            ] {
                var bytes = original
                let range = try #require(bytes.range(of: Data(old.utf8)))
                bytes.replaceSubrange(range, with: Data(replacement.utf8))
                try bytes.write(to: kindFile)
                let (_, status, errors) = try m22Build(root: root,
                    sources: [("Malformed.kt", "import fixture.Kind\n@Kind<String> class Invalid")],
                    name: name + ".jar", classpath: [malformed.path] + runtime)
                #expect(status != 0)
                #expect(errors.contains { $0.severity == .error })
            }
        }
    }

}

extension JVMBackendTests {
    @Test
    func importedFinalMethodKeepsGenericResultAndNullability() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Stream<T>(val item: T)
            open class Base {
                open fun existing(): Stream<String> = Stream("parent")
            }
            class Reader : Base() {
                fun reminders(): Stream<String?> = Stream("DroidKaigi")
                override fun existing(): Stream<String> = Stream("child")
            }
            fun <T> Stream<T>.first(): T = item
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() { println(Reader().reminders().first()?.length) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "10\n")
            let rejected = """
            import fixture.*
            fun reject(): Int = Reader().reminders().first().length
            """
            let (_, rejectExit, _) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedSuspendResultPreservesConcreteCollectionElements() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            data class Id(val text: String)
            class Store {
                suspend fun read(): Set<Id> = setOf(Id("DroidKaigi"))
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun write(ids: Set<Id>) { println(ids.first().text) }
            suspend fun main() {
                val ids = Store().read()
                write(ids)
                write(ids + setOf(Id("next")))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\nDroidKaigi\n")
        }
    }
}
#endif
