#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

private final class JVMOwnStdlibCache: @unchecked Sendable {
    static let shared = JVMOwnStdlibCache()
    private let lock = NSLock()
    private var artifact: URL?
    func library() throws -> URL {
        lock.lock(); defer { lock.unlock() }
        if let artifact { return artifact }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("kswiftk-own-jvm-stdlib-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let output = root.appendingPathComponent("kswiftk-stdlib.jar")
        let options = CompilerOptions(moduleName: "OwnStdlib", inputs: [], outputPath: output.path, emit: .jvmJar, target: .hostDefault(), stdlibOnly: true)
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
        artifact = output
        return output
    }
}

extension JVMBackendTests {
    func ownStdlibLibrary() throws -> URL { try JVMOwnStdlibCache.shared.library() }

    func runRuntimeParity(_ source: String, expected: String, mode: EmitMode = .jvmClass, root: URL) throws {
        let official = try m11Runtime()
        let library = try JVMOwnStdlibCache.shared.library()
        for (name, runtime) in [("official", official), ("own", library.path)] {
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: name + (mode == .jvmJar ? ".jar" : "-classes"), mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
        }
        _ = try jvmTool("kotlinc", ["hello.kt", "-cp", official, "-d", "reference.jar"], root: root)
        let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + official, "HelloKt"])
        #expect(reference.stdout == expected)
        #expect(reference.stderr.isEmpty)
        let foreignConsumer = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + library.path, "HelloKt"])
        #expect(foreignConsumer.stdout == expected)
        #expect(foreignConsumer.stderr.isEmpty)
    }

    func runRuntimeParity(_ source: String, expected: String, mode: EmitMode = .jvmClass) throws {
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: mode, root: root)
        }
    }

    func assertOwnStdlibOutput(
        _ source: String,
        expected: String,
        mode: EmitMode = .jvmClass,
        fileName: String = "Main.kt",
        mainClass: String = "MainKt",
        extraClasspath: [String] = [],
        checkPrecompiledKotlinConsumer: Bool = false,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let cp = [stdlib.path] + extraClasspath
            let (app, exit, diagnostics) = try m22Build(
                root: root,
                sources: [(fileName, source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: cp
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))", sourceLocation: sourceLocation)
            var consumers = [app]
            if checkPrecompiledKotlinConsumer {
                _ = try jvmTool("kotlinc", [fileName, "-d", "precompiled.jar"], root: root)
                consumers.append(root.appendingPathComponent("precompiled.jar"))
            }
            for consumer in consumers {
                let runCP = ([consumer.path] + cp).joined(separator: ":")
                let run = try java(["-cp", runCP, mainClass])
                #expect(run.stdout == expected, sourceLocation: sourceLocation)
                #expect(run.stderr.isEmpty, sourceLocation: sourceLocation)
            }
        }
    }

    func ownStdlibRuntime() throws -> URL {
        try JVMOwnStdlibCache.shared.library()
    }

    @Test
    func ownStdlibMapFilterUsesJavaEntrySet() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;

            public class JavaMapFilter {
                public static void main(String[] args) {
                    Map<Integer, String> input = new LinkedHashMap<>();
                    input.put(7, "seven");
                    input.put(8, null);
                    input.put(9, "nine");
                    System.out.println(MapsKt.filter(input, entry -> entry.getValue() != null));
                    System.out.println(input);
                }
            }
            """
            try source.write(to: root.appendingPathComponent("JavaMapFilter.java"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaMapFilter.java"], root: root)
            try #require(compilation.exitCode == 0, Comment(rawValue: compilation.stderr))
            let execution = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "JavaMapFilter"])
            #expect(execution.exitCode == 0, Comment(rawValue: execution.stderr))
            #expect(execution.stdout == "{7=seven, 9=nine}\n{7=seven, 8=null, 9=nine}\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func kuu4569OfficialKotlinConsumerUsesLinkedSetOfVarargABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val set = linkedSetOf("a", "b", "a")
                println(set.size)
                println(set)
                println(linkedSetOf<String>())
            }
            """
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.stdout == "2\n[a, b]\n[]\n")
            #expect(execution.stderr.isEmpty)

            try assertJVMAppOutput(root: root, sources: [("consumer.kt", source)], name: "own-consumer.jar", mode: .jvmJar, classpath: [library.path], mainClass: "ConsumerKt", expected: "2\n[a, b]\n[]\n", expectEmptyStderr: true)
        }
    }

    @Test
    func officialKotlinConsumerUsesOwnedMapEntryBuiltins() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun read(entry: Map.Entry<Number, String?>): String = "${entry.key}:${entry.value}"

            fun replace(entry: MutableMap.MutableEntry<Int, String?>): String? = entry.setValue("new")

            fun main() {
                val mutable: MutableMap<Int, String?> = linkedMapOf(7 to null)
                val projected: Map<out Number, String?> = mutable
                java.lang.System.out.println(read(projected.entries.iterator().next()))
                java.lang.System.out.println(replace(mutable.entries.iterator().next()))
                java.lang.System.out.println(read(projected.entries.iterator().next()))
                java.lang.System.out.println(mutable[7])
            }
            """#
            try source.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            // The java helper enables -Xverify:all.
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "7:null\nnull\n7:new\nnew\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownedIntArrayLastIndexPreservesKotlinSourceAndJavaGetter() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.collections.arrayLastIndex
            import kotlin.collections.lastIndex

            fun main() {
                val values = intArrayOf(10, 20, 30)
                println(values.arrayLastIndex())
                println(values.lastIndex)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let kotlin = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(kotlin.stdout == "2\n2\n")
            #expect(kotlin.stderr.isEmpty)

            try """
            import kotlin.collections.ArraysKt;

            public class JavaGetterConsumer {
                public static void main(String[] args) throws Exception {
                    System.out.println(ArraysKt.getLastIndex(new int[] {10, 20}));
                    System.out.println(ArraysKt.class.getDeclaredMethod("arrayLastIndex", int[].class).isSynthetic());
                }
            }
            """.write(to: root.appendingPathComponent("JavaGetterConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaGetterConsumer.java"], root: root)
            let javaConsumer = try java(["-cp", root.path + ":" + library.path, "JavaGetterConsumer"])
            #expect(javaConsumer.stdout == "1\ntrue\n")
            #expect(javaConsumer.stderr.isEmpty)
        }
    }

    @Test
    func kuu4543JavaConsumerCompilesStringsKtVarargFacade() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            public class JavaStringsConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.StringsKt.split("a;b,c", new String[] {";", ","}, false, 0));
                }
            }
            """.write(to: root.appendingPathComponent("JavaStringsConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaStringsConsumer.java"], root: root)
            let execution = try java(["-cp", root.path + ":" + library.path, "JavaStringsConsumer"])
            #expect(execution.stdout == "[a, b, c]\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapAsSequenceCapturesOneLiveEntriesView() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.AbstractSet;
            import java.util.Iterator;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import java.util.Set;
            import kotlin.collections.MapsKt;
            import kotlin.sequences.Sequence;

            public final class MapSequenceView {
                public static final class CountingMap extends LinkedHashMap<Integer,String> {
                    int entries;
                    int cursors;
                    @Override public Set<Map.Entry<Integer,String>> entrySet() {
                        entries++;
                        Set<Map.Entry<Integer,String>> view = super.entrySet();
                        return new AbstractSet<Map.Entry<Integer,String>>() {
                            @Override public int size() { return view.size(); }
                            @Override public Iterator<Map.Entry<Integer,String>> iterator() {
                                cursors++;
                                return view.iterator();
                            }
                        };
                    }
                }

                public static void main(String[] args) {
                    CountingMap source = new CountingMap();
                    source.put(7, null);
                    Sequence<Map.Entry<Number, CharSequence>> view = MapsKt.<Number,CharSequence>asSequence(source);
                    System.out.println(source.entries + ":" + source.cursors);
                    source.put(8, "eight");
                    Iterator<Map.Entry<Number, CharSequence>> first = view.iterator();
                    System.out.println(first.next().getKey() + ":" + first.next().getValue());
                    Iterator<Map.Entry<Number, CharSequence>> second = view.iterator();
                    System.out.println(second.next().getKey() + ":" + source.entries + ":" + source.cursors);
                }
            }
            """#
            let file = root.appendingPathComponent("MapSequenceView.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapSequenceView"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "1:0\n7:eight\n7:1:2\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func classpathExtensionShadowsStdlibBitReinterpret() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let extSource = """
            package ext
            fun Float.myCustomBits(): Int = 777
            fun Float.toBits(): Int = 888
            """
            try extSource.write(to: root.appendingPathComponent("ext.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["ext.kt", "-d", "extlib.jar"], root: root)
            let extlib = root.appendingPathComponent("extlib.jar").path

            let consumer = """
            import ext.myCustomBits
            import ext.toBits
            fun main() {
                println(1.5f.myCustomBits())
                println(1.5f.toBits())
            }
            """
            let app = try m22Build(root: root, sources: [("consumer.kt", consumer)], name: "app.jar", mode: .jvmJar, classpath: [extlib])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + extlib + ":" + library.path, "ConsumerKt"])
            #expect(run.stdout == "777\n888\n")
            #expect(run.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", extlib, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + extlib + ":" + m11Runtime(), "ConsumerKt"])
            #expect(reference.stdout == "777\n888\n")
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test
    func ownedCollectionIndexingKeepsPropertyAndLegacyFunctionABIs() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.collections.indices
            import kotlin.collections.lastIndex

            fun main() {
                val list: List<String> = java.util.Arrays.asList("a", "b", "c")
                val collection: Collection<String> = java.util.Arrays.asList("a", "b")
                println(list.lastIndex)
                println(list.lastIndex())
                println(list.indices().last)
                println(collection.indices.last)
                println(collection.indices().last)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "consumer.kt", "-d", "consumer.jar"], root: root)
            let kotlin = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(kotlin.stdout == "2\n2\n2\n1\n1\n")
            #expect(kotlin.stderr.isEmpty)

            try """
            import java.util.Arrays;
            import java.util.Collection;
            import java.util.List;
            import kotlin.collections.CollectionsKt;

            public class JavaCollectionIndexing {
                public static void main(String[] args) {
                    List<? extends CharSequence> list = Arrays.asList("a", "b", "c");
                    Collection<String> collection = Arrays.asList("a", "b");
                    System.out.println(CollectionsKt.getLastIndex(list));
                    System.out.println(CollectionsKt.lastIndex(list));
                    System.out.println(CollectionsKt.indices(list).getLast());
                    System.out.println(CollectionsKt.getIndices(collection).getLast());
                    System.out.println(CollectionsKt.indices(collection).getLast());
                }
            }
            """.write(to: root.appendingPathComponent("JavaCollectionIndexing.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaCollectionIndexing.java"], root: root)
            let javaConsumer = try java(["-cp", root.path + ":" + library.path, "JavaCollectionIndexing"])
            #expect(javaConsumer.stdout == "2\n2\n2\n1\n1\n")
            #expect(javaConsumer.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibBitReinterpretFunctionsBuildAndRun() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let consumer = """
            fun Double.implicitToBits(): Long = toBits()
            fun main() {
                println(1.5f.toBits())
                println(1.5f.toRawBits())
                println(1.5.toBits())
                println(1.5.toRawBits())
                println(1.5.implicitToBits())
            }
            """
            let app = try m22Build(root: root, sources: [("consumer.kt", consumer)], name: "app.jar", mode: .jvmJar)
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + library.path, "ConsumerKt"])
            #expect(run.stdout == "1069547520\n1069547520\n4609434218613702656\n4609434218613702656\n4609434218613702656\n")
            #expect(run.stderr.isEmpty)
        }
    }

    // These named tests already call repositoryStdlibRuntimeRegression, but
    // still need the separate official Kotlin compiler → owned runtime route.
    private static let separatelyNamedOwnStdlibCases = [
        "nonReifiedCallableReferenceAdapters",
        "defaultedVarargCallableReferenceAdapters",
    ]

    private static let ownStdlibCases = [
        "genericClassesAndFunctionsExecute",
        "genericInterfaceBridgesAndBounds",
        "lambdasClosuresHigherOrderAndSharedMutation",
        "extensionFunctionsReceiverLambdasAndNestedReceivers",
    ]

    @Test
    func boundedNestedGenericOverloadsKeepSelectedJVMBindings() throws {
        let mode: EmitMode = .jvmClass
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("boundedNestedGenericOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("boundedNestedGenericOverloads.out"), encoding: .utf8)
        for reversed in [false, true] {
            var lines = source.components(separatedBy: "\n")
            if reversed {
                for index in lines.indices.dropLast() where
                    lines[index].contains("String): String") && lines[index + 1].contains("Int): String")
                {
                    lines.swapAt(index, index + 1)
                }
            }
            try withWorkspace { root in
                try assertJVMAppOutput(root: root, sources: [("hello.kt", lines.joined(separator: "\n"))], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: [library.path], mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)
            }
        }
    }

    @Test
    func boundedNestedGenericOverloadsPreserveJVMRejections() throws {
        let mode: EmitMode = .jvmClass
        let cases = [
            "fun <T> value(): T = \"x\" as T\nfun choose(value: String): String = value\nfun choose(value: Int): String = \"int\"\nfun main() { choose(value()) }",
            "fun <T : String> value(): T = \"x\" as T\nfun main() { val actual = value() }",
            "fun <T : String> value(): T = \"x\" as T\nfun choose(value: Int): String = \"int\"\nfun main() { choose(value()) }",
        ]
        try withWorkspace { root in
            for source in cases {
                let result = try compile(source, root: root, mode: .jvmClass)
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.severity == .error && $0.code.hasPrefix("KSWIFTK-SEMA") })
                #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
                #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path))
            }
        }
    }

    @Test(arguments: Self.ownStdlibCases)
    func repositoryStdlibRuntimeRegression(name: String) throws {
        let mode: EmitMode = .jvmClass
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: .jvmClass, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let package = source.components(separatedBy: "\n").first(where: { $0.hasPrefix("package ") }).map { $0.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines) + "." } ?? ""
            let result = try java(["-cp", app.0.path + ":" + library.path, package + "HelloKt"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapQuantifiersUseJavaIsEmpty() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.Map;
            import java.util.LinkedHashMap;
            import kotlin.collections.MapsKt;

            public final class Quantifiers {
                static final class CountingMap extends LinkedHashMap<Integer,String> {
                    int queries;
                    @Override public boolean isEmpty() {
                        queries++;
                        return super.isEmpty();
                    }
                }

                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    System.out.println(MapsKt.<Number,CharSequence>any(empty) + ":" + MapsKt.<Number,CharSequence>none(empty));
                    CountingMap populated = new CountingMap();
                    populated.put(7, null);
                    System.out.println(MapsKt.<Number,CharSequence>any(populated) + ":" + MapsKt.<Number,CharSequence>none(populated));
                    System.out.println(populated.queries);
                }
            }
            """#
            let file = root.appendingPathComponent("Quantifiers.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "Quantifiers"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "false:true\ntrue:false\n2\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibOrdinaryClassLoaderPreservesIsolatedMetadataAndProxy() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package isolated
            import kotlin.reflect.*
            @Retention(AnnotationRetention.RUNTIME)
            annotation class Mark(val value: String)
            sealed class Root { class Child : Root() }
            class Container { companion object { const val ANSWER = 42 } }
            class Payload
            class Factory { fun create(): Payload = Payload() }
            fun run() {
                val loader = Root.Child().javaClass.classLoader
                println(loader != null)
                println(loader !== ClassLoader.getSystemClassLoader())
                println("".javaClass.classLoader == null)
                val child = Root::class.sealedSubclasses.single()
                println(child == Root.Child::class)
                println(Container.Companion::class.objectInstance === Container.Companion)
                println(Container.Companion::ANSWER.call())
                val mark = Mark::class.constructors.single().call("custom")
                println(mark.value)
                println(mark.javaClass.classLoader === loader)
                val result = Factory::class.members.first { it.name == "create" }.returnType.classifier
                println(result == Payload::class)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            try """
            import java.net.URLClassLoader;
            import java.nio.file.Path;
            public final class LoadProbe {
                public static void main(String[] args) throws Exception {
                    try (var loader = new URLClassLoader(new java.net.URL[]{Path.of(args[0]).toUri().toURL()}, ClassLoader.getSystemClassLoader())) {
                        Class<?> entry = loader.loadClass("isolated.ProbeKt");
                        if (entry.getClassLoader() != loader) throw new AssertionError("wrong loader");
                        entry.getMethod("run").invoke(null);
                    }
                }
            }
            """.write(to: root.appendingPathComponent("LoadProbe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            _ = try jvmTool("javac", ["LoadProbe.java"], root: root)
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "LoadProbe", root.appendingPathComponent("consumer.jar").path])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\ntrue\ntrue\ntrue\n42\ncustom\ntrue\ntrue\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassComponentTypePreservesAnnotationClassArrays() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            annotation class Types(val classes: Array<KClass<*>>)
            fun main() {
                val ctor = Types::class.constructors.single()
                val value = ctor.call(arrayOf(String::class, Int::class, Array<String>::class))
                println(value.classes.joinToString("|") { it.qualifiedName!! })
                println(value.classes[0] == String::class)
                println(value.classes[1] == Int::class)
                println(value.classes[2] == Array<String>::class)
                println(value == Types(arrayOf(String::class, Int::class, Array<String>::class)))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "kotlin.String|kotlin.Int|kotlin.Array\ntrue\ntrue\ntrue\ntrue\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassInstanceRetainsBoxedAndValueClassSemantics() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            interface Face
            open class Parent
            class Child : Parent(), Face
            class Other
            @JvmInline value class Token(val value: Int)
            class Reader { fun twice(token:Token) = Token(token.value * 2) }
            fun verifyValueClass() {
                val member = Reader::class.members.first { it.name == "twice" }
                println(member.call(Reader(), Token(3)))
                println(Token::class.isInstance(Token(9)))
                println(Token::class.isInstance(9))
            }

            fun main() {
                val child: Any = Child()
                println(Parent::class.isInstance(child))
                println(Face::class.isInstance(child))
                println(Other::class.isInstance(child))
                println(Child::class.isInstance(null))
                println(Int::class.isInstance(3))
                println(Int::class.isInstance(3L))
                println(Boolean::class.isInstance(true))
                println(Array<String>::class.isInstance(arrayOf("x")))
                println(Array<String>::class.isInstance(arrayOf(3)))
                println(IntArray::class.isInstance(intArrayOf(3)))
                println(IntArray::class.isInstance(arrayOf(3)))
                println(Any::class.isInstance(null))
                verifyValueClass()
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\nfalse\nfalse\nToken(value=6)\ntrue\nfalse\n")
        }
    }

    @Test
    func ownStdlibDeclaredMemberArraysPreserveOverloadAndFieldIdentity() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            object Singleton
            class Container { companion object }
            class Sample(@JvmField val count: Int) {
                fun call(value: Int): String = "int:" + value
                fun call(value: String): String = "text:" + value
            }
            fun main() {
                println(Singleton::class.objectInstance === Singleton)
                println(Container.Companion::class.objectInstance === Container.Companion)
                println(Sample::class.members.first { it.name == "count" }.call(Sample(7)))
                val target = Sample::class.members.filter { it.name == "call" }
                println(target.size)
                val results = mutableListOf<String>()
                for (member in target) {
                    // Resolve overloaded method via its return from a known applicable invocation.
                    try { results.add(member.call(Sample(7), 3) as String) } catch (_: IllegalArgumentException) { results.add(member.call(Sample(7), "x") as String) }
                }
                println(results.sorted().joinToString("|"))
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "true\ntrue\n7\n2\nint:3|text:x\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassAnnotationAndNestedClasses() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.full.*
            annotation class Mark(val name: String = "default", val amount: Int = 7)
            class Outer {
                class Nested
                object Singleton
                interface Face
            }
            fun main() {
                println(Outer::class.nestedClasses.map { it.simpleName!! }.sorted().joinToString("|"))
                println(Outer.Nested::class.nestedClasses.size)
                val ctor = Mark::class.constructors.single()
                println(ctor.parameters.map { it.name + ":" + it.isOptional }.joinToString("|"))
                val mark = ctor.callBy(emptyMap())
                println(mark.name + ":" + mark.amount)
                println(ctor.call("explicit", 9).name)
            }
            """.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Probe.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ProbeKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "Face|Nested|Singleton\n0\nname:true|amount:true\ndefault:7\nexplicit\n")
        }
    }

    @Test
    func ownStdlibOrdinaryClassHierarchyPreservesGenericReflection() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import java.util.List;
            interface JavaFace<T> {}
            class JavaBase<T> {}
            public class JavaCombo<T> extends JavaBase<List<T>> implements JavaFace<T> {}
            """.write(to: root.appendingPathComponent("JavaCombo.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["JavaCombo.java"], root: root)
            try """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            interface Face<out T> { fun value(): T }
            open class Base { fun inherited(): Int = 7 }
            class Child : Base(), Face<String> { override fun value() = "x" }
            fun shape(type: KType): String = (type.classifier as? KClass<*>)?.qualifiedName
                ?: (type.classifier as KTypeParameter).name
            fun main() {
                println(Child::class.supertypes.map { shape(it) }.joinToString("|"))
                println(Child::class.members.first { it.name == "inherited" }.call(Child()))
                val supers = JavaCombo::class.supertypes
                println(supers.map { shape(it) }.joinToString("|"))
                val nested = supers[0].arguments[0].type!!
                println(shape(nested))
                println(shape(nested.arguments[0].type!!))
                println(nested.arguments[0].type!!.classifier == supers[1].arguments[0].type!!.classifier)
            }
            """.write(to: root.appendingPathComponent("Hierarchy.kt"), atomically: true, encoding: .utf8)
            let classpath = root.path + ":" + library.path
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", classpath, "Hierarchy.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath, "HierarchyKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "Base|Face\n7\nJavaBase|JavaFace\nkotlin.collections.List\nT\ntrue\n")

            // Kotlin stdlib-only lambda rendering, not kotlin-reflect's richer rendering.
            try """
            fun main() {
                val fn: (Int) -> String = { it.toString() }
                println(fn.toString())
            }
            """.write(to: root.appendingPathComponent("Lambda.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-Xlambdas=class", "-no-stdlib", "-no-reflect", "-cp", library.path, "Lambda.kt", "-d", "lambda.jar"], root: root)
            let lambda = try java(["-cp", root.appendingPathComponent("lambda.jar").path + ":" + library.path, "LambdaKt"])
            #expect(lambda.exitCode == 0)
            #expect(lambda.stderr.isEmpty)
            #expect(lambda.stdout == "Function1<java.lang.Integer, java.lang.String>\n")
        }
    }

    @Test
    func ownStdlibMapPredicateQuantifiersPreserveCallbackContracts() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapPredicateQuantifiers {
                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    Function1<Map.Entry<? extends Number,? extends CharSequence>, Boolean> never =
                        value -> { throw new AssertionError("empty map callback"); };
                    System.out.println(MapsKt.<Number,CharSequence>any(empty, never));
                    System.out.println(MapsKt.<Number,CharSequence>all(empty, never));
                    System.out.println(MapsKt.<Number,CharSequence>none(empty, never));

                    Map<Integer,String> populated = new LinkedHashMap<>();
                    populated.put(7, null);
                    populated.put(8, "eight");
                    StringBuilder seen = new StringBuilder();
                    Function1<Map.Entry<? extends Number,? extends CharSequence>, Boolean> test = e -> {
                        seen.append(e.getKey());
                        return e.getValue() == null;
                    };
                    System.out.println(MapsKt.<Number,CharSequence>any(populated, test) + ":" + seen);
                    seen.setLength(0);
                    System.out.println(MapsKt.<Number,CharSequence>all(populated, test) + ":" + seen);
                    seen.setLength(0);
                    System.out.println(MapsKt.<Number,CharSequence>none(populated, test) + ":" + seen);
                }
            }
            """#
            let file = root.appendingPathComponent("MapPredicateQuantifiers.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapPredicateQuantifiers"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "false\ntrue\ntrue\ntrue:7\nfalse:78\nfalse:7\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapEntryTraversalMatchesJavaAndKotlinCallbacks() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.Unit;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapEntryTraversal {
                public static void main(String[] args) {
                    StringBuilder result = new StringBuilder();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Unit> action = entry -> {
                        result.append(entry.getKey()).append(':').append(entry.getValue()).append(';');
                        return Unit.INSTANCE;
                    };
                    Map<Integer, String> empty = Collections.emptyMap();
                    MapsKt.<Number, CharSequence>forEach(empty, action);
                    System.out.println(result.length());

                    Map<Integer, String> map = new LinkedHashMap<>();
                    map.put(7, null);
                    map.put(8, "eight");
                    MapsKt.<Number, CharSequence>forEach(map, action);
                    System.out.println(result);
                    result.setLength(0);
                    map.forEach((key, value) -> result.append(key).append(':').append(value).append(';'));
                    System.out.println(result);
                }
            }
            """#
            let file = root.appendingPathComponent("MapEntryTraversal.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapEntryTraversal"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "0\n7:null;8:eight;\n7:null;8:eight;\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibRepeatableContainerMarker() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        try withWorkspace { root in
            let app = try m22Build(root: root, sources: [("marker.kt", "@Repeatable annotation class Tag(val value: Int)")], name: "marker.jar", mode: .jvmJar, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            try """
            public class MarkerConsumer {
                public static void main(String[] args) {
                    Class<?> container = Tag.class.getAnnotation(java.lang.annotation.Repeatable.class).value();
                    System.out.println(container.isAnnotationPresent(kotlin.jvm.internal.RepeatableContainer.class));
                    System.out.println(kotlin.jvm.internal.RepeatableContainer.class.getAnnotation(java.lang.annotation.Retention.class).value());
                }
            }
            """.write(to: root.appendingPathComponent("MarkerConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", app.0.path + ":" + library.path, "MarkerConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + app.0.path + ":" + library.path, "MarkerConsumer"])
            #expect(result.stdout == "true\nRUNTIME\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapNotNullMatchesProjectedJavaSignature() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.Collections;
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapNullableMapping {
                public static void main(String[] args) {
                    Map<Integer,String> empty = Collections.emptyMap();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> never =
                        entry -> { throw new AssertionError("empty map callback"); };
                    System.out.println(MapsKt.<Number,CharSequence,Integer>mapNotNull(empty, never));

                    Map<Integer,String> populated = new LinkedHashMap<>();
                    populated.put(7, null); populated.put(8, "eight"); populated.put(9, "n");
                    StringBuilder visited = new StringBuilder();
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> transform = entry -> {
                        visited.append(entry.getKey());
                        return entry.getValue() == null ? null : entry.getValue().length();
                    };
                    System.out.println(MapsKt.<Number,CharSequence,Integer>mapNotNull(populated, transform));
                    System.out.println(visited);
                }
            }
            """#
            let file = root.appendingPathComponent("MapNullableMapping.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapNullableMapping"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "[]\n[5, 1]\n789\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibLazyConcurrencyAndJavaConsumer() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlibInterop/LazyConsumer.java")
        try withWorkspace { root in
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("LazyConsumer.java"))
            _ = try jvmTool("javac", ["-cp", library.path, "LazyConsumer.java"], root: root)
            let result = try java(["-cp", root.path + ":" + library.path, "LazyConsumer"])
            #expect(result.stdout == "lazy modes, monitors, publication, retry and null: OK\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibPreservesLegacySequenceFlatMapIndexedJavaABI() throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let sourceName = "LegacySequenceFlatMapIndexedConsumer"
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlibInterop/\(sourceName).java")
        try withWorkspace { root in
            let source = root.appendingPathComponent(fixture.lastPathComponent)
            try FileManager.default.copyItem(at: fixture, to: source)
            let compilation = try jvmTool("javac", ["--release", "8", "-cp", library.path, source.path], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, sourceName])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "legacy indexed Sequence ABI: OK\n")
            #expect(result.stderr.isEmpty)
        }
    }

    @Test(arguments: Self.separatelyNamedOwnStdlibCases + Self.ownStdlibCases)
    func officialKotlinRuntimeRegression(name: String) throws {
        let library = try JVMOwnStdlibCache.shared.library()
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent(name + ".kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            try source.write(to: root.appendingPathComponent("hello.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", m11Runtime(), "-d", "consumer.jar"], root: root)
            let package = source.components(separatedBy: "\n").first(where: { $0.hasPrefix("package ") }).map { $0.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines) + "." } ?? ""
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, package + "HelloKt"])
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibClassPredicatesPreserveReflectionAndAnnotations() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.*
            import kotlin.reflect.full.*
            interface Marker
            annotation class Kinds(val classes: Array<KClass<*>>)
            @Repeatable @Retention(AnnotationRetention.RUNTIME)
            annotation class Tag(val value: String)
            @Tag("first") @Tag("second") class Tagged
            fun main() {
                println(Marker::class.supertypes.map { (it.classifier as KClass<*>).qualifiedName }.joinToString("|"))
                println(java.lang.Runnable::class.supertypes.map { (it.classifier as KClass<*>).qualifiedName }.joinToString("|"))
                println(Array<String>::class.isSubclassOf(Array<String>::class))
                println(Array<String>::class.isSubclassOf(Array<Any>::class))
                println(IntArray::class.isSubclassOf(Any::class))
                val ctor = Kinds::class.constructors.single()
                val annotation = ctor.call(arrayOf(String::class, Int::class))
                println(annotation.classes.map { it.qualifiedName }.joinToString("|"))
                println(Tagged::class.annotations.map { (it as Tag).value }.joinToString("|"))
            }
            """
            try source.write(to: root.appendingPathComponent("Predicates.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Predicates.kt", "-d", "consumer.jar"], root: root)
            let result = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "PredicatesKt"])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == "kotlin.Any\nkotlin.Any\ntrue\nfalse\ntrue\nkotlin.String|kotlin.Int\nfirst|second\n")
        }
    }

    @Test
    func ownStdlibMapCollectionDestinationsPreserveJavaABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.ArrayList;
            import java.util.LinkedHashMap;
            import java.util.LinkedHashSet;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            import kotlin.jvm.functions.Function1;

            public final class MapDestinations {
                public static void main(String[] args) {
                    Map<Integer,String> values = new LinkedHashMap<>();
                    values.put(2, null); values.put(7, "seven"); values.put(8, "e");
                    ArrayList<Object> all = new ArrayList<>();
                    LinkedHashSet<Number> present = new LinkedHashSet<>();
                    all.add("start"); present.add(10);
                    Function1<Map.Entry<? extends Number, ? extends CharSequence>, Integer> transform =
                        entry -> entry.getValue() == null ? null : entry.getValue().length();
                    System.out.println(MapsKt.<Number,CharSequence,Integer,ArrayList<Object>>mapTo(values, all, transform) == all);
                    System.out.println(MapsKt.<Number,CharSequence,Integer,LinkedHashSet<Number>>mapNotNullTo(values, present, transform) == present);
                    System.out.println(all);
                    System.out.println(present);
                }
            }
            """#
            let file = root.appendingPathComponent("MapDestinations.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapDestinations"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n[start, null, 5, 1]\n[10, 5, 1]\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibMapOrEmptyRetainsLegacyJavaCompatibility() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            import java.util.LinkedHashMap;
            import java.util.Map;
            import kotlin.collections.MapsKt;
            public final class MapOrEmptyABI {
                public static void main(String[] args) {
                    Map<Integer, CharSequence> absent = MapsKt.<Integer, CharSequence>orEmpty(null);
                    Map<Integer, String> provided = new LinkedHashMap<>();
                    provided.put(7, null);
                    Map<Integer, CharSequence> retained = MapsKt.<Integer, CharSequence>orEmpty(provided);
                    System.out.println(absent == MapsKt.<Integer, CharSequence>emptyMap());
                    System.out.println((Object) retained == provided);
                    System.out.println(retained);
                }
            }
            """#
            let file = root.appendingPathComponent("MapOrEmptyABI.java")
            try source.write(to: file, atomically: true, encoding: .utf8)
            let compiled = try javac(["-cp", library.path, "-d", root.path, file.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "MapOrEmptyABI"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n{7=null}\n")
            #expect(execution.stderr.isEmpty)
        }
    }

}
#endif
