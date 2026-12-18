#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
            let classes = root.appendingPathComponent("classes").path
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
    func importsJavaClassBoundsForPlatformOverrides() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Behavior<V extends Behavior.View> {
                public static class View {}
                public static class Widget extends View {}
                public boolean dependsOn(V child) { return false; }
                public static boolean dispatch(Behavior<Widget> behavior, Widget child) {
                    return behavior.dependsOn(child);
                }
            }
            """.write(to: root.appendingPathComponent("Behavior.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Behavior.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [dependency]
            let source = """
            import fixture.Behavior

            class Candidate : Behavior<Behavior.Widget>() {
                override fun dependsOn(child: Behavior.Widget?): Boolean = child == null
            }

            // A Java `V extends View` bound is a platform type — nullable
            // type arguments like `Widget?` must not be rejected.
            fun acceptsNullableBound(b: Behavior<Behavior.Widget?>): Boolean = true

            fun main() {
                println(Behavior.dispatch(Candidate(), null))
                println(Behavior.dispatch(Candidate(), Behavior.Widget()))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "true\nfalse\n")

            let rejected = """
            import fixture.Behavior
            fun invalid() = Behavior<String>()
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaGenericOverloadsContextualizeEmptyCollectionFactories() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Tools {
                public static <T> T copy(T value) { return value; }
                public static <T> T copy(Class<T> token) { return null; }
            }
            """.write(to: root.appendingPathComponent("Tools.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let result = try jvmTool("javac", ["--release", "8", "-d", classes, "Tools.java"], root: root)
            try #require(result.exitCode == 0, "\(result.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Tools.*
                            fun main() {
                                val map: Map<Int, String> = copy(mutableMapOf())
                                val list: List<String> = copy(listOf())
                                val type: String? = copy(String::class.java)
                                println(map.size)
                                println(list.size)
                                println(type)
                            }
                            """,
                root: root,
                expected: "0\n0\nnull\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaDurationConversionsMatchKotlinAndLinkPrecompiledCallers() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let file = "DurationProbe.kt"
            let source = """
            import java.time.Duration as JavaDuration
            import kotlin.time.Duration
            import kotlin.time.DurationUnit
            import kotlin.time.toDuration
            import kotlin.time.toJavaDuration
            import kotlin.time.toKotlinDuration

            fun main() {
                val negative = (-1_250_000_001L).toDuration(DurationUnit.NANOSECONDS)
                val normalized = negative.toJavaDuration()
                println(normalized.toString())
                println(normalized.toKotlinDuration().inWholeNanoseconds)
                val wide = 4_700_000_000_123L.toDuration(DurationUnit.MILLISECONDS)
                println(wide.toJavaDuration().toKotlinDuration().inWholeMilliseconds)
                println(Duration.INFINITE.toJavaDuration().getSeconds())
                println(JavaDuration.ofSeconds(Long.MIN_VALUE, 0L).toKotlinDuration().isInfinite())
            }
            """
            try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            let referenceJar = root.appendingPathComponent("reference.jar")
            let compiled = try jvmTool("kotlinc", [file, "-d", referenceJar.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", referenceJar.path + ":" + official, "DurationProbeKt"])
            let precompiled = try java(["-Xverify:all", "-cp", referenceJar.path + ":" + own.path, "DurationProbeKt"])
            #expect(precompiled.stdout == reference.stdout)
            try assertJVMAppOutput(root: root, sources: [(file, source)], classpath: [own.path], mainClass: "DurationProbeKt", expected: reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaBoundedGenericResultUsesTheErasedMethodDescriptor() throws {
        try withWorkspace { root in
            let sources = [
                "View": "public class View {}",
                "Label": """
                    public class Label extends View {
                        public String title() { return "label"; }
                    }
                    """,
                "Lookup": """
                    public class Lookup {
                        @SuppressWarnings("unchecked")
                        public <T extends View> T find(int id) { return (T) new Label(); }
                    }
                    """,
            ]
            for (name, source) in sources {
                try ("package dep;\n" + source).write(
                    to: root.appendingPathComponent(name + ".java"), atomically: true, encoding: .utf8
                )
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps"] + sources.keys.sorted().map { $0 + ".java" }, root: root)
            let dependencies = root.appendingPathComponent("deps").path
            let source = """
                import dep.Label
                import dep.Lookup

                fun main() {
                    val lookup = Lookup()
                    val explicit = lookup.find<Label>(1)
                    val inferred: Label = lookup.find(2)
                    println(explicit.title())
                    println(inferred.title())
                }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmClass, classpath: [dependencies])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let result = try java(["-cp", "\(classes):\(dependencies)", "HelloKt"])
            #expect(result.stdout == "label\nlabel\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaListSubinterfacesShareKotlinListNominal() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Items<T> extends java.util.List<T> {}
            """.write(to: root.appendingPathComponent("Items.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class Strings extends java.util.AbstractList<String> implements Items<String> {
                public int size() { return 1; }
                public String get(int index) { return "ok"; }
                public static Items<String> value() { return new Strings(); }
            }
            """.write(to: root.appendingPathComponent("Strings.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Items.java", "Strings.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Items
                            import fixture.Strings
                            import java.util.*
                            fun first(items: Items<String>): String = items[0]
                            fun asList(items: Items<String>): List<String> = items
                            fun main() {
                                val items = Strings.value()
                                println(first(items))
                                println(asList(items)[0])
                            }
                            """,
                root: root,
                expected: "ok\nok\n",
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
    func javaSAMCallbacksPreservePlatformNullability() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Listener<T> {
                void onEvent(T value, Events error);
            }
            """.write(to: root.appendingPathComponent("Listener.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Events {
                public void subscribe(Listener<Events> listener) {
                    listener.onEvent(this, null);
                    listener.onEvent(null, this);
                }
                public void subscribeFlag(Listener<Boolean> listener) {
                    listener.onEvent(true, null);
                    listener.onEvent(false, null);
                }
                @Override public String toString() { return "ready"; }
            }
            """.write(to: root.appendingPathComponent("Events.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Events.java", "Listener.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Events
            fun main() {
                Events().subscribe { value, error ->
                    if (error != null) {
                        println("offline")
                        println(value == null)
                    } else {
                        println(value)
                    }
                }
                Events().subscribeFlag { flag, _ ->
                    println(if (flag) "yes" else "no")
                }
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "ready\noffline\ntrue\nyes\nno\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
