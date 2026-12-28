#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func metroEntryWirePreservesWideIDsUnicodeKeysAndValidation() throws {
        let empty = try #require(LeanParser.metroEntrySelection(owners: []))
        guard case let .success(emptyIDs) = empty else {
            Issue.record("Empty graph should select no entries")
            return
        }
        #expect(emptyIDs.isEmpty)

        let result = try #require(LeanParser.metroEntrySelection(owners: [
            (interfaces: [1], methods: [(id: 0x10203, key: "z", isAbstract: true, isSuspend: false, parameterCount: 0, isUnit: false)]),
            (interfaces: [0], methods: [(id: 7, key: "é", isAbstract: true, isSuspend: false, parameterCount: 0, isUnit: false)]),
        ]))
        guard case let .success(ids) = result else {
            Issue.record("Valid graph should select both entries")
            return
        }
        #expect(ids == [0x10203, 7])

        let rejected = try #require(LeanParser.metroEntrySelection(owners: [
            (interfaces: [], methods: [(id: 9, key: "a", isAbstract: true, isSuspend: true, parameterCount: 0, isUnit: false)]),
        ]))
        guard case let .invalid(id) = rejected else {
            Issue.record("Suspended entry should be rejected")
            return
        }
        #expect(id == 9)
    }

    @Test
    func metroGraphResolvesQualifiedClasspathBindingsAndCachesPerGraph() throws {
        try withWorkspace { root in
            let annotations: [String: String] = [
                "DependencyGraph": """
                Class<?> scope();
                @Retention(RetentionPolicy.RUNTIME) @interface Factory {}
                """,
                "Provides": "",
                "Inject": "",
                "Qualifier": "",
                "SingleIn": "Class<?> scope();",
                "ContributesTo": "Class<?> scope(); Class<?>[] replaces() default {};",
                "ContributesBinding": "Class<?> scope(); Class<?>[] replaces() default {};",
                "ContributesIntoSet": "Class<?> scope(); Class<?>[] replaces() default {};",
                "Binds": "",
                "IntoSet": "",
                "Origin": "Class<?> value();",
                "GraphExtension": """
                Class<?> scope();
                @Retention(RetentionPolicy.RUNTIME) @interface Factory {}
                """,
            ]
            var files: [String] = []
            for (name, body) in annotations.sorted(by: { $0.key < $1.key }) {
                let path = name + ".java"
                try """
                package dev.zacsweers.metro;
                import java.lang.annotation.Retention;
                import java.lang.annotation.RetentionPolicy;
                @Retention(RetentionPolicy.RUNTIME)
                public @interface \(name) { \(body) }
                """.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
                files.append(path)
            }
            let fixtures = [
                "CreateGraphKt.java": """
                package dev.zacsweers.metro;
                public final class CreateGraphKt {
                    public static <T> T createGraphFactory() { throw new AssertionError(); }
                }
                """,
                "MetroContribution.java": """
                package dev.zacsweers.metro.internal;
                import java.lang.annotation.*;
                @Retention(RetentionPolicy.RUNTIME)
                public @interface MetroContribution { Class<?> scope(); }
                """,
                "Library.java": """
                package fixture;
                import dev.zacsweers.metro.*;
                import dev.zacsweers.metro.internal.MetroContribution;
                import java.lang.annotation.*;
                public final class Library {
                    public static final class Scope {}
                    public static final class ChildScope {}
                    public static final class ScreenScope {}
                    @Qualifier @Retention(RetentionPolicy.RUNTIME) public @interface Qualified {}
                    @ContributesTo(scope=Scope.class)
                    public interface Providers {
                        @Provides @Qualified
                        default String qualified(String input) { return input + "!"; }
                        @Provides
                        default int size(java.util.Set<? extends Message> messages) { return messages.size(); }
                    }
                    public interface Message { String text(); }
                    public interface EntryBase { String classpathValue(); }
                    @GraphExtension(scope=ChildScope.class)
                    public interface Child {
                        Message message();
                        Screen.Factory screens();
                    }
                    @GraphExtension(scope=ScreenScope.class)
                    public interface Screen {
                        long number();
                        Message message();
                        @GraphExtension.Factory @ContributesTo(scope=ChildScope.class)
                        interface Factory { Screen open(@Provides long number); }
                    }
                    @Inject @SingleIn(scope=Scope.class) @ContributesBinding(scope=Scope.class) @ContributesIntoSet(scope=Scope.class)
                    public static final class Implementation implements Message {
                        private final String text;
                        public Implementation(@Qualified String text) { this.text = text; }
                        public String text() { return text; }
                        @MetroContribution(scope=Scope.class) @Origin(Implementation.class)
                        public interface Contribution {
                            abstract class BindsMirror {
                                @Binds public abstract Message bind(Implementation value);
                                @Binds @IntoSet public abstract Message intoSet(Implementation value);
                            }
                        }
                    }
                }
                """,
            ]
            for (path, source) in fixtures.sorted(by: { $0.key < $1.key }) {
                try source.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
                files.append(path)
            }
            let dependency = try jvmTool("javac", ["--release", "8", "-d", "deps"] + files, root: root)
            try #require(dependency.exitCode == 0, "\(dependency.stderr)")
            let classpath = root.appendingPathComponent("deps").path
            let source = """
            import dev.zacsweers.metro.*
            import fixture.Library
            @DependencyGraph(scope = Library.Scope::class)
            interface Graph : Library.EntryBase {
                val message: Library.Message
                val implementation: Library.Implementation
                val count: Int
                val child: Library.Child
                @DependencyGraph.Factory
                interface Factory { fun create(@Provides input: String): Graph }
            }
            fun main() {
                val factory = createGraphFactory<Graph.Factory>()
                val first = factory.create("first")
                val second = factory.create("second")
                println(first.message.text())
                println(second.message.text())
                println(first.message === first.implementation)
                println(first.message === second.message)
                println(first.count)
                println(first.classpathValue())
                val child = first.child
                val screen = child.screens().open(19L)
                println(screen.number())
                println(screen.message() === first.message && child.message() === first.message)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "first!\nsecond!\ntrue\nfalse\n1\nfirst\n19\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classpath], mainClass: "MainKt", useJarLauncher: false)
        }
    }

    @Test
    func metroQualifierValuesUseCanonicalDefaultAndElementOrderKeys() throws {
        try withWorkspace { root in
            let annotations: [String: String] = [
                "DependencyGraph": """
                Class<?> scope();
                @Retention(RetentionPolicy.RUNTIME) @interface Factory {}
                """,
                "Provides": "",
                "Inject": "",
                "Qualifier": "",
                "ContributesTo": "Class<?> scope();",
            ]
            var files: [String] = []
            for (name, body) in annotations.sorted(by: { $0.key < $1.key }) {
                let path = name + ".java"
                try """
                package dev.zacsweers.metro;
                import java.lang.annotation.Retention;
                import java.lang.annotation.RetentionPolicy;
                @Retention(RetentionPolicy.RUNTIME)
                public @interface \(name) { \(body) }
                """.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
                files.append(path)
            }
            try """
            package dev.zacsweers.metro;
            public final class CreateGraphKt {
                public static <T> T createGraphFactory() { throw new AssertionError(); }
            }
            """.write(to: root.appendingPathComponent("CreateGraphKt.java"), atomically: true, encoding: .utf8)
            files.append("CreateGraphKt.java")
            try """
            package fixture;
            import dev.zacsweers.metro.*;
            import java.lang.annotation.*;

            public final class Library {
                public static final class Scope {}
                @Retention(RetentionPolicy.RUNTIME) public @interface Details {
                    String first() default "d";
                    String second() default "e";
                }
                @Qualifier @Retention(RetentionPolicy.RUNTIME) public @interface Named {
                    String value();
                    int version() default 1;
                    String[] tags() default {};
                    Details details() default @Details;
                }
                public static final class Implementation {
                    public final String first;
                    public final String second;
                    public final String third;
                    @Inject public Implementation(
                        @Named(value="one", version=1, tags={"x","y"}, details=@Details(first="d", second="e")) String first,
                        @Named(details=@Details(second="e", first="d"), tags={"x","y"}, version=1, value="one") String second,
                        @Named(value="two", version=2, tags={"y","x"}) String third
                    ) {
                        this.first = first;
                        this.second = second;
                        this.third = third;
                    }
                }
                @ContributesTo(scope=Scope.class)
                public interface Providers {
                    @Provides @Named(tags={"x","y"}, value="one")
                    default String one() { return "one-value"; }
                    @Provides @Named(value="two", version=2, tags={"y","x"})
                    default String two() { return "two-reversed-array"; }
                }
            }
            """.write(to: root.appendingPathComponent("Library.java"), atomically: true, encoding: .utf8)
            files.append("Library.java")
            let dependency = try jvmTool("javac", ["--release", "8", "-d", "deps"] + files, root: root)
            try #require(dependency.exitCode == 0, "\(dependency.stderr)")
            let classpath = root.appendingPathComponent("deps").path
            let source = """
            import dev.zacsweers.metro.*
            import dev.zacsweers.metro.createGraphFactory
            import fixture.Library
            @DependencyGraph(scope = Library.Scope::class)
            interface Graph {
                val implementation: Library.Implementation
                @DependencyGraph.Factory
                interface Factory { fun create(): Graph }
            }
            fun main() {
                val graph = createGraphFactory<Graph.Factory>().create()
                println(graph.implementation.first)
                println(graph.implementation.second)
                println(graph.implementation.third)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "one-value\none-value\ntwo-reversed-array\n", moduleName: "M22", inputName: "Main.kt", classpath: [classpath], mainClass: "MainKt", useJarLauncher: false)
        }
    }

}

extension JVMBackendTests {
    @Test
    func metroUsesLogicalValueClassKeysAcrossImportedGraphExtension() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let metro = """
            package dev.zacsweers.metro
            import kotlin.reflect.KClass
            annotation class DependencyGraph(val scope: KClass<*>) { annotation class Factory }
            annotation class GraphExtension(val scope: KClass<*>) { annotation class Factory }
            annotation class Provides
            annotation class ContributesTo(val scope: KClass<*>)
            annotation class Inject
            inline fun <reified T : Any> createGraphFactory(): T = error("intrinsic")
            """
            let provider = """
            package fixture
            import dev.zacsweers.metro.*
            @JvmInline value class Input(val text: String)
            @JvmInline value class Tag(val text: String)
            interface AppScope
            interface ScreenScope
            @GraphExtension(ScreenScope::class)
            interface Screen {
                val message: Message
                @Provides fun tag(): Tag = Tag("tag")
                @GraphExtension.Factory @ContributesTo(AppScope::class)
                interface Factory {
                    fun open(@Provides value: Input): Screen
                }
            }
            @Inject class Message(val input: Input, val tag: Tag, val raw: String) {
                fun render(): String = input.text + ":" + tag.text + ":" + raw
            }
            """
            try metro.write(to: root.appendingPathComponent("CreateGraph.kt"), atomically: true, encoding: .utf8)
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["-jvm-target", "17", "CreateGraph.kt", "Provider.kt", "-d", dependency.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import dev.zacsweers.metro.*
            import fixture.*
            @DependencyGraph(AppScope::class)
            interface Graph {
                val screens: Screen.Factory
                @DependencyGraph.Factory
                interface Factory { fun create(@Provides raw: String): Graph }
            }
            fun main() {
                val graph = createGraphFactory<Graph.Factory>().create("root")
                println(graph.screens.open(Input("first")).message.render())
                println(graph.screens.open(Input("second")).message.render())
            }
            """
            let classpath = [dependency.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "first:tag:root\nsecond:tag:root\n")
        }
    }
}
#endif
