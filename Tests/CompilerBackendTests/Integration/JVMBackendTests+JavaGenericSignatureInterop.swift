#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaGenericClasspathSignaturesPreserveSamBoundsAndRawTypes() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            import java.util.Collections;
            import java.util.Map;
            import java.util.concurrent.Callable;

            public final class Contracts {
                public static final Map<String, String> IDS = Collections.singletonMap("name", "value");
                public final Map<String, String> instanceIds = Collections.singletonMap("instance", "value");
                public static <T extends Number> T from(Callable<? extends T> factory) throws Exception {
                    return factory.call();
                }
                public interface Publisher<T> {}
                public static class Flow<T> implements Publisher<T> {
                    public static final Map<String, Integer> COUNTS = Collections.singletonMap("count", 7);
                    public static <T> Flow<T> of(T value) { return new Flow<T>(); }
                    public static <T> Flow<T> defer(Callable<? extends Publisher<? extends T>> factory) throws Exception {
                        factory.call();
                        return new Flow<T>();
                    }
                }
                public static class Frame {}
                public static class Item<T> {
                    public boolean same(Item other) { return false; }
                }
                public static class RefinedItem extends Item<Frame> {}
            }
            """.write(to: root.appendingPathComponent("Contracts.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Contracts.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [dependency, stdlib.path]
            let source = """
            import fixture.Contracts
            import fixture.Contracts.Flow

            class Item : Contracts.RefinedItem() {
                override fun same(other: Contracts.Item<*>): Boolean = true
            }

            fun main() {
                val ids: Map<String, String> = Contracts.IDS
                println(ids["name"])
                val nestedCounts: Map<String, Int> = Flow.COUNTS
                val instanceIds: Map<String, String> = Contracts().instanceIds
                check(nestedCounts["count"] == 7 && instanceIds["instance"] == "value")
                val number: Int = Contracts.from { 42 }
                println(number)
                val flow: Flow<String> = Flow.defer { Flow.of("one") }
                println(flow != null)
                println(Item().same(Contracts.Item<String>()))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "value\n42\ntrue\ntrue\n")

            let rejected = """
            import fixture.Contracts
            fun invalid() = Contracts.from<String> { "no" }
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }

    @Test
    func javaFunctionZeroSignaturesPreserveRawAndProjectedResultTypes() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package interop;
            import kotlin.jvm.functions.Function0;
            public final class Callbacks {
              public static String exact(Function0<String> f) { return f.invoke(); }
              public static String covariant(Function0<? extends String> f) { return f.invoke(); }
              public static Object wildcard(Function0<?> f) { return f.invoke(); }
              public static Object raw(Function0 f) { return f.invoke(); }
              public static Function0<String> factory() { return () -> "factory"; }
              public static Function0<?> starFactory() { return () -> "star-factory"; }
              public static Function0 rawFactory() { return () -> "raw-factory"; }
            }
            """.write(to: root.appendingPathComponent("Callbacks.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-cp", stdlib.path, "-d", dependency, "Callbacks.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [dependency, stdlib.path]
            let source = """
            import interop.Callbacks
            fun main() {
             println(Callbacks.exact { "exact" })
             println(Callbacks.covariant { "covariant" })
             println(Callbacks.wildcard { "wildcard" })
             println(Callbacks.raw { "raw" })
             println(Callbacks.factory()())
             println(Callbacks.starFactory()())
             println(Callbacks.rawFactory()())
             println(Callbacks.wildcard { null })
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "callback-classes", mode: .jvmClass, classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for runtime in [stdlib.path, try m11Runtime()] {
                let run = try java(["-Xverify:all", "-cp", [app.path, dependency, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "exact\ncovariant\nwildcard\nraw\nfactory\nstar-factory\nraw-factory\nnull\n")
            }

            let rejected = """
            import interop.Callbacks
            fun invalid() = Callbacks.exact { 42 }
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.message.contains("Return type mismatch") })
        }
    }

    @Test
    func javaParameterizedFunctionInterfacesRetainInputsAndResults() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package interop;
            import kotlin.jvm.functions.Function1;
            import kotlin.jvm.functions.Function2;
            import kotlin.jvm.functions.Function22;
            public final class Callbacks {
                public static String one(Function1<String,String> callback) { return callback.invoke("one"); }
                public static int two(Function2<? super String, ? super Integer, ? extends Integer> callback) {
                    return callback.invoke("two", 4);
                }
                public static Function1<String,String> factory() { return value -> value + "!"; }
                public static Function2<String,Integer,String> factory2() { return (value,count) -> value + count; }
                public static int max(Function22<Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer,Integer> callback) { return callback.invoke(1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22); }
                public static String unsupportedUnitInput(Function1<kotlin.Unit,String> callback) { return callback.invoke(kotlin.Unit.INSTANCE); }
                public static Object unsupportedRawInput(Function1 callback) { return null; }
                public static Object unsupportedReversedInput(Function1<? extends String,?> callback) { return null; }
                public static Object wildcardResult(Function1<String,?> callback) { return callback.invoke("value"); }
            }
            """.write(to: root.appendingPathComponent("Callbacks.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-cp", stdlib.path, "-d", dependency, "Callbacks.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [dependency, stdlib.path]
            let source = """
            import interop.Callbacks
            fun main() {
                println(Callbacks.one { it + "!" })
                println(Callbacks.two { text, count -> text.length + count })
                println(Callbacks.factory()("factory"))
                println(Callbacks.factory2()("count", 9))
                println(Callbacks.wildcardResult { it.length })
                println(Callbacks.max { first, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, last -> first + last })
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "callback-classes", mode: .jvmClass, classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for runtime in [stdlib.path, try m11Runtime()] {
                let run = try java(["-Xverify:all", "-cp", [app.path, dependency, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "one!\n7\nfactory!\ncount9\n5\n23\n")
            }

            let rejected = """
            import interop.Callbacks
            fun wrongResult() = Callbacks.one { 42 }
            fun wrongInput() = Callbacks.one { value: Int -> value.toString() }
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469" })
            #expect(errors.contains { $0.severity == .error && $0.message.contains("Lambda parameter") })
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaGenericMemberReturnAndSamPreserveTypeArguments() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public final class Tasks {
                public interface Listener<T> { void accept(T value); }
                public static final class Task<T> {
                    private final T value;
                    public Task(T value) { this.value = value; }
                    public void listen(Listener<? super T> receiver) { receiver.accept(value); }
                }
                public static final class Item { public String getTitle() { return "resolved"; } }
                public static Task<Item> task() { return new Task<>(new Item()); }
                public static String choose(boolean flag) { return "primitive"; }
                public static String choose(Boolean flag) { return flag == null ? "nullable" : "boxed"; }
            }
            """.write(to: root.appendingPathComponent("Tasks.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency, "Tasks.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Tasks
            fun main() = Tasks.task().listen { item -> println(item.title) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "resolved\n")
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
    func javaGenericSignaturesRetainNestedPrimitiveArrayComponents() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package interop;
            import java.util.*;
            public final class ArraysApi {
                public static List<int[]> ints() { return Collections.singletonList(new int[]{4, 7}); }
                public static Map<String,long[]> longs() { return Collections.singletonMap("l", new long[]{1234567890123L}); }
                public static List<Integer[]> boxed() { return Collections.singletonList(new Integer[]{3, 9}); }
                public static int sum(List<int[]> arrays) { return arrays.get(0)[0] + arrays.get(1)[0]; }
                public static List<boolean[]> booleans() { return Collections.singletonList(new boolean[]{true,false}); }
                public static List<char[]> chars() { return Collections.singletonList(new char[]{'x','y'}); }
                public static List<int[][]> matrices() { return Collections.singletonList(new int[][]{{1,2},{3,4}}); }
            }
            """.write(to: root.appendingPathComponent("ArraysApi.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "ArraysApi.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import interop.ArraysApi
            fun main() {
                val ints: List<IntArray> = ArraysApi.ints()
                println(ints[0][1])
                val longs: Map<String, LongArray> = ArraysApi.longs()
                println(longs["l"]!![0])
                val boxed: List<Array<Int>> = ArraysApi.boxed()
                println(boxed[0][1])
                val matrices: List<Array<IntArray>> = ArraysApi.matrices()
                println(matrices[0][1][0])
                println(ArraysApi.sum(listOf(intArrayOf(5),intArrayOf(6))))
                println(ArraysApi.booleans()[0][1])
                println(ArraysApi.chars()[0][0])
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app-classes", mode: .jvmClass, classpath: [classes, own.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for runtime in [own.path, try m11Runtime()] {
                let run = try java(["-Xverify:all", "-cp", [app.path, classes, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "7\n1234567890123\n9\n3\n11\nfalse\nx\n")
            }
            let rejected = """
            import interop.ArraysApi
            fun invalid() = ArraysApi.sum(listOf(arrayOf(5),arrayOf(6)))
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: [classes, own.path])
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0473" })
        }
    }
}
extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func boxedResultGenericSignaturePreservesNominalTopology(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            package fixture
            import kotlin.reflect.KClass
            fun input(f: (Result<Int>) -> Int): Int = 7
            fun output(f: (Int) -> Result<String?>): Int = 8
            fun nested(f: (Result<Result<Int>>) -> Result<String?>): Int = 9
            fun list(values: List<Result<Int>>): Int = values.size
            fun klass(value: KClass<Result<Int>>): Int = 12
            fun direct(value: Result<Int>): Result<Int> = value
            fun array(values: Array<Result<Int>>): Int = values.size
            fun nullable(value: Result<Int>?): Result<Int>? = value
            fun ordinary(f: (Int) -> String): Int = 11
            """
            try source.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let pinned = try jvmTool("kotlinc", ["Provider.kt", "-d", "pinned.jar"], root: root)
            try #require(pinned.exitCode == 0, "\(pinned.stderr)")
            let (generated, exit, diagnostics) = try m22Build(root: root,
                sources: [("Provider.kt", source)], name: mode == .jvmJar ? "generated.jar" : "generated-classes",
                mode: mode, classpath: runtime.components(separatedBy: ":"))
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let inspector = """
            import java.lang.reflect.*;
            public class SignatureInspector {
                static String nominal(Type t) {
                    if (t instanceof WildcardType) {
                        WildcardType w = (WildcardType) t;
                        return nominal(w.getLowerBounds().length != 0 ? w.getLowerBounds()[0] : w.getUpperBounds()[0]);
                    }
                    if (t instanceof ParameterizedType) {
                        ParameterizedType p = (ParameterizedType) t;
                        StringJoiner args = new StringJoiner(",", "<", ">");
                        for (Type a : p.getActualTypeArguments()) args.add(nominal(a));
                        return nominal(p.getRawType()) + args.toString();
                    }
                    return t.getTypeName();
                }
                public static void main(String[] args) throws Exception {
                    Class<?> provider = Class.forName("fixture.ProviderKt");
                    for (String name : new String[]{"input", "output", "nested", "list", "klass", "ordinary"}) {
                        Method method = Arrays.stream(provider.getDeclaredMethods())
                            .filter(m -> m.getName().equals(name)).findFirst().orElseThrow(AssertionError::new);
                        System.out.println(name + "=" + nominal(method.getGenericParameterTypes()[0]));
                    }
                }
            }
            """
            try ("import java.util.*;\n" + inspector).write(to: root.appendingPathComponent("SignatureInspector.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["--release", "8", "-d", "inspect", "SignatureInspector.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            func reflected(_ provider: String) throws -> String {
                let run = try java(["-Xverify:all", "-cp", [root.appendingPathComponent("inspect").path, provider, runtime].joined(separator: ":"), "SignatureInspector"])
                try #require(run.exitCode == 0, "\(run.stderr)")
                return run.stdout
            }
            // Existing wildcard policy is independent of the nominal type
            // topology. Compare the latter without changing variance here.
            let oracle = try reflected(root.appendingPathComponent("pinned.jar").path)
            #expect(oracle.contains("kotlin.Result<kotlin.Result<java.lang.Integer>>"))
            #expect(try reflected(generated.path) == oracle)

            let classBytes: [UInt8]
            if mode == .jvmJar {
                let archive = try ZipArchive(data: Data(contentsOf: generated))
                let entry = try #require(archive.entries.first { $0.name == "fixture/ProviderKt.class" })
                classBytes = try archive.contents(of: entry)
            } else {
                classBytes = Array(try Data(contentsOf: generated.appendingPathComponent("fixture/ProviderKt.class")))
            }
            var reader = JVMClassReader(bytes: classBytes)
            let info = try reader.read()
            let descriptors = Dictionary(uniqueKeysWithValues: info.methods.map { ($0.name, $0.descriptor) })
            #expect(descriptors["input"] == "(Lkotlin/jvm/functions/Function1;)I")
            #expect(descriptors["output"] == "(Lkotlin/jvm/functions/Function1;)I")
            #expect(descriptors["nested"] == "(Lkotlin/jvm/functions/Function1;)I")
            #expect(descriptors["list"] == "(Ljava/util/List;)I")
            #expect(descriptors["direct"] == "(Ljava/lang/Object;)Ljava/lang/Object;")
            #expect(descriptors["array"] == "([Ljava/lang/Object;)I")
            #expect(descriptors["nullable"] == "(Ljava/lang/Object;)Ljava/lang/Object;")
        }
    }
}
#endif
