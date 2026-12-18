#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaClassTokenDeterminesImportedMethodResultType() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture;

            public final class Services {
                public interface Signal {}

                public static final class Alarm implements Signal {
                    public String ring() { return "ring"; }
                }

                public <T> T getService(Class<T> serviceType) {
                    return serviceType.cast(new Alarm());
                }

                public <T extends Signal> T castService(String value, Class<T> type) {
                    if (!value.equals("alarm")) throw new IllegalArgumentException();
                    return type.cast(new Alarm());
                }
            }
            """
            try provider.write(to: root.appendingPathComponent("Services.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "Services.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency.path, own.path]
            let source = """
            import fixture.Services
            fun main() {
                val services = Services()
                val alarm = services.getService(Services.Alarm::class.java)
                println(alarm.ring())
                println(services.castService("alarm", Services.Alarm::class.java).ring())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "ring\nring\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedInfixMemberKeepsOwnerTypeParameter() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Provided<T>(val value: T)
            class Local<T> {
                infix fun provides(value: T): Provided<T> = Provided(value)
                fun providePlain(value: String): String = value
            }
            fun local(): Local<String> = Local()
            fun read(value: Provided<String>): String = value.value
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() { println(read(local() provides "DroidKaigi")) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\n")

            let rejected = """
            import fixture.local
            fun reject() { local() providePlain "DroidKaigi" }
            """
            let (_, rejectExit, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
            #expect(errors.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0307"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func generatedJvmOverloadDoesNotShadowDeclaredMember() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Tracer {
                fun instant(name: String): String = name
                @JvmOverloads
                fun instant(name: String, callback: (String) -> Unit = {}) { callback(name) }
                @JvmOverloads
                fun other(name: String, suffix: String = "!"): String = name + suffix
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Tracer
            fun main() {
                val tracer = Tracer()
                println(tracer.instant("declared"))
                tracer.instant("callback") { println(it) }
                println(tracer.other("retained"))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "declared\ncallback\nretained!\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedMangledMembersKeepTheirValueParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline
            value class Size(val packed: Long)
            fun size(packed: Long): Size = Size(packed)
            interface Shape {
                fun outline(size: Size): String
            }
            class Box : Shape {
                override fun outline(size: Size): String = "packed:" + size.packed
                fun outline(size: Long): String = "raw:" + size
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() {
                val box = Box()
                val shape: Shape = box
                println(shape.outline(size(7L)))
                println(box.outline(size = size(8L)))
                println(box.outline(9L))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "packed:7\npacked:8\nraw:9\n")
        }
    }
}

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
    func classpathReachabilityIncludesImplicitSignatureTypes() throws {
        try withWorkspace { root in
            let javaSources = [
                "Factory": "public class Factory { public static Payload make() { return new Payload(); } }",
                "Payload": "public class Payload { public String message() { return \"reachable\"; } }",
                "Unused": "public class Unused {}",
            ]
            let sourceNames = try javaSources.keys.sorted().map { name in
                let filename = name + ".java"
                try javaSources[name]!.write(to: root.appendingPathComponent(filename), atomically: true, encoding: .utf8)
                return filename
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps"] + sourceNames, root: root)
            let classpath = root.appendingPathComponent("deps").path
            let source = "fun main() { println(Factory.make().message()) }"
            try assertJVMOutputInWorkspace(source, root: root, expected: "reachable\n", classpath: [classpath], useJarLauncher: false)
            let options = CompilerOptions(
                moduleName: "JVMTest", inputs: [root.appendingPathComponent("hello.kt").path],
                outputPath: root.appendingPathComponent("hello.jar").path,
                emit: .jvmJar, target: .hostDefault(), jvmClasspath: [classpath]
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try LoadSourcesPhase().run(ctx)
            try JVMPreparationPhase().run(ctx)
            let imports = try #require(ctx.jvmImports)
            #expect(imports.hasClassFile("Unused"))
            let stubs = imports.declarationFiles.compactMap { imports.sourceClasses[$0]?.name }
            #expect(Set(stubs) == ["Factory", "Payload"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathRepeatableAnnotationUsesTheOriginalContainer() throws {
        try withWorkspace { root in
            let dependency = """
            package api;
            import java.lang.annotation.Repeatable;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            @Retention(RetentionPolicy.RUNTIME)
            @Repeatable(Note.Notes.class)
            public @interface Note {
                String value();
                @Retention(RetentionPolicy.RUNTIME)
                public @interface Notes { Note[] value(); }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Note.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["-d", classes.path, "Note.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.Note
            @Note("first")
            @Note("second")
            class Subject
            """
            let classpath = [classes.path]
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Subject.kt", source)], name: "app.jar", classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let caller = """
            import api.Note;
            class Runner {
                public static void main(String[] args) {
                    for (Note note : Subject.class.getAnnotationsByType(Note.class)) {
                        System.out.println(note.value());
                    }
                }
            }
            """
            try caller.write(to: root.appendingPathComponent("Runner.java"), atomically: true, encoding: .utf8)
            let runClasspath = ([app.path] + classpath).joined(separator: ":")
            let runner = try jvmTool("javac", ["-cp", runClasspath, "-d", classes.path, "Runner.java"], root: root)
            try #require(runner.exitCode == 0, "\(runner.stderr)")
            let run = try java(["-Xverify:all", "-cp", runClasspath, "Runner"])
            #expect(run.stdout == "first\nsecond\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedMemberExtensionUsesLogicalValueClassReceiver() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline value class Dp(val value: Float)
            @JvmInline value class Sp(val value: Float)
            class Box<T>(val v: T)
            interface Density {
                fun Dp.toPx(): Float = value * 2f
                fun Sp.toPx(): Float = value * 3f
                // Mangled overloads sharing `scale(Lfixture/Box;F)F`: the
                // generic `Box<String>` parameter must compare as `Box`.
                fun scale(b: Box<String>, d: Dp): Float = d.value
                fun scale(b: Box<String>, d: Sp): Float = d.value * 10f
            }
            fun density(): Density = object : Density {}
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-jvm-default=no-compatibility", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() {
                println(with(density()) { Dp(4f).toPx() })
                println(with(density()) { Sp(4f).toPx() })
                println(density().scale(Box("x"), Dp(4f)))
                println(density().scale(Box("x"), Sp(4f)))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "8.0\n12.0\n4.0\n40.0\n")
        }
    }
}
#endif
