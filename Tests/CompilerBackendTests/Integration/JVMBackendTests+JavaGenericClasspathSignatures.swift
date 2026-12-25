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
                public static <T extends Number> T from(Callable<? extends T> factory) throws Exception {
                    return factory.call();
                }
                public interface Publisher<T> {}
                public static class Flow<T> implements Publisher<T> {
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
#endif
