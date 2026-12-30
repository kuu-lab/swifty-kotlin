#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private func readOnlyListProvider(_ root: URL) throws -> URL {
        let provider = """
        package fixture
        interface ImmutableList<E> : List<E> {
            override fun subList(fromIndex: Int, toIndex: Int): ImmutableList<E>
        }
        interface PersistentList<E> : ImmutableList<E> {
            fun add(item: E): PersistentList<E>
            fun clear(): PersistentList<E>
        }
        private class Persistent<E>(private val elements: List<E>) : PersistentList<E>, List<E> by elements {
            override fun subList(fromIndex: Int, toIndex: Int): ImmutableList<E> =
                Persistent(elements.subList(fromIndex, toIndex))
            override fun add(item: E): PersistentList<E> = Persistent(elements + item)
            override fun clear(): PersistentList<E> = Persistent(emptyList())
        }
        fun items(): PersistentList<String> = Persistent(listOf("DroidKaigi", "next"))
        """
        try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
        let library = root.appendingPathComponent("provider.jar")
        let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
        try #require(compiled.exitCode == 0, "\(compiled.stderr)")
        return library
    }

    @Test
    func importedReadOnlyListKeepsCovariantSubListAndPersistentMethods() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let library = try readOnlyListProvider(root)
            let classpath = [library.path, own.path]
            let source = """
            import fixture.items
            fun main() {
                val items = items()
                val list: List<String> = items.subList(0, 1)
                println(list.first())
                val appended = items.add("third") as List<*>
                val cleared = items.clear() as List<*>
                println(appended.size)
                println(cleared.size)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\n3\n0\n")
        }
    }

    @Test
    func importedCovariantSelfResultKeepsOwnerTypeArguments() throws {
        try withWorkspace { root in
            let library = try readOnlyListProvider(root)
            let index = try JVMClasspathIndex.load([library.path])
            let owner = try #require(index.classes["fixture/ImmutableList"])
            let physical = try #require(owner.methods.first { $0.name == "subList" })
            #expect(physical.descriptor == "(II)Lfixture/ImmutableList;")
            #expect(physical.genericSignature == "(II)Lfixture/ImmutableList<TE;>;")
            #expect(owner.bridgeMethods.contains { $0.name == physical.name && $0.descriptor == "(II)Ljava/util/List;" })
            let classpath = [library.path] + (try m11Runtime()).components(separatedBy: ":")
            let source = """
            import fixture.ImmutableList
            import fixture.items
            fun main() {
                val items = items()
                val exact: ImmutableList<String> = items.subList(0, 1)
                val list: List<String> = exact
                println(list.first())
                val appended = items.add("third") as List<*>
                val cleared = items.clear() as List<*>
                println(appended.size)
                println(cleared.size)
            }
            """
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], mode: mode,
                                       classpath: classpath, expected: "DroidKaigi\n3\n0\n")
            }
            let (_, failure, diagnostics) = try m22Build(root: root, sources: [("Invalid.kt", """
                import fixture.ImmutableList
                import fixture.items
                fun invalid(): ImmutableList<Int> = items().subList(0, 1)
                """)], name: "invalid.jar", classpath: classpath)
            #expect(failure != 0)
            #expect(diagnostics.contains { $0.severity == .error })
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaWorkManagerLookalikeRemainsAnOrdinaryStaticMethod() throws {
        try withWorkspace { root in
            let fixtures = [
                "OneTimeWorkRequest.java": """
                package androidx.work;
                public final class OneTimeWorkRequest {
                    public static final class Builder {
                        private final Class<?> type;
                        public Builder(Class<?> type) { this.type = type; }
                        public String marker() { return type.getSimpleName(); }
                    }
                }
                """,
                "OneTimeWorkRequestKt.java": """
                package androidx.work;
                public final class OneTimeWorkRequestKt {
                    public static OneTimeWorkRequest.Builder OneTimeWorkRequestBuilder() {
                        return new OneTimeWorkRequest.Builder(String.class);
                    }
                }
                """,
                "ListenableWorker.java": "package androidx.work; public abstract class ListenableWorker {}",
            ]
            for (name, source) in fixtures {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "deps"] + fixtures.keys.sorted(), root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            let dependency = root.appendingPathComponent("deps.jar")
            let index = try JVMClasspathIndex.load([dependency.path])
            #expect(index.oneTimeWorkRequestConstructor == nil)
            let source = """
            import androidx.work.OneTimeWorkRequestKt
            fun main() {
                println(OneTimeWorkRequestKt.OneTimeWorkRequestBuilder().marker())
            }
            """
            let runtime = try m11Runtime()
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], mode: .jvmClass,
                                   classpath: [dependency.path] + runtime.components(separatedBy: ":"), mainClass: "HelloKt", expected: "String\n", expectEmptyStderr: true)
        }
    }

    @Test(arguments: ["context", "hilt"])
    func javaAndroidXLookalikesUseOrdinaryStaticMethods(framework: String) throws {
        try withWorkspace { root in
            let facade: String
            let fixtures: [String: String]
            let source: String
            let expected: String
            switch framework {
            case "context":
                facade = "androidx/core/content/ContextKt"
                fixtures = [
                    "Context.java": """
                    package android.content;
                    public class Context {}
                    """,
                    "ContextCompat.java": """
                    package androidx.core.content;
                    public final class ContextCompat {
                        public static <T> T getSystemService(android.content.Context context, Class<T> type) { return type.cast("compat-service"); }
                    }
                    """,
                    "ContextKt.java": """
                    package androidx.core.content;
                    public final class ContextKt {
                        public static Object getSystemService(android.content.Context context) { return "java-context-service"; }
                    }
                    """
                ]
                source = """
                import android.content.Context
                import androidx.core.content.ContextKt
                fun main() {
                    println(ContextKt.getSystemService(Context()))
                }
                """
                expected = "java-context-service\n"
            case "hilt":
                facade = "androidx/hilt/navigation/compose/HiltViewModelKt"
                fixtures = [
                    "Composer.java": """
                    package androidx.compose.runtime;
                    public interface Composer {}
                    """,
                    "HiltViewModelKt.java": """
                    package androidx.hilt.navigation.compose;
                    public final class HiltViewModelKt {
                        public static androidx.lifecycle.ViewModel hiltViewModel(androidx.lifecycle.ViewModelStoreOwner owner, androidx.compose.runtime.Composer composer, int changed, int defaults) {
                            return new androidx.lifecycle.ViewModel();
                        }
                    }
                    """,
                    "ViewModel.java": """
                    package androidx.lifecycle;
                    public class ViewModel { public String marker() { return "java-hilt-viewmodel"; } }
                    """,
                    "ViewModelStoreOwner.java": """
                    package androidx.lifecycle;
                    public interface ViewModelStoreOwner {}
                    """
                ]
                source = """
                import androidx.hilt.navigation.compose.HiltViewModelKt
                fun main() {
                    println(HiltViewModelKt.hiltViewModel(null, null, 0, 0).marker())
                }
                """
                expected = "java-hilt-viewmodel\n"
            default:
                preconditionFailure("Unknown AndroidX fixture")
            }
            let runtime = try m11Runtime()
            for (name, content) in fixtures {
                try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let compiled = try jvmTool("javac", ["--release", "8", "-cp", runtime, "-d", "deps"] + fixtures.keys.sorted(), root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            let dependency = root.appendingPathComponent("deps.jar")
            let index = try JVMClasspathIndex.load([dependency.path])
            #expect(index.classes[facade]?.hasKotlinMetadata == false)
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], mode: .jvmClass,
                                   classpath: [dependency.path] + runtime.components(separatedBy: ":"), mainClass: "HelloKt",
                                   expected: expected, expectEmptyStderr: true)
        }
    }

    @Test
    func importedWorkManagerBuilderKeepsConcreteWorkerAndRequest() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package androidx.work
            open class ListenableWorker
            open class WorkRequest {
                abstract class Builder<B, W>(protected val worker: java.lang.Class<out ListenableWorker>) {
                    abstract fun setInitialDelay(delay: Long): B
                    abstract fun build(): W
                }
            }
            class OneTimeWorkRequest(val label: String) : WorkRequest() {
                class Builder(worker: java.lang.Class<out ListenableWorker>) :
                    WorkRequest.Builder<Builder, OneTimeWorkRequest>(worker) {
                    private var delay = 0L
                    override fun setInitialDelay(delay: Long): Builder {
                        this.delay = delay
                        return this
                    }
                    override fun build(): OneTimeWorkRequest = OneTimeWorkRequest(worker.simpleName + ":" + delay)
                }
            }
            inline fun <reified W : ListenableWorker> OneTimeWorkRequestBuilder(): OneTimeWorkRequest.Builder =
                OneTimeWorkRequest.Builder(W::class.java)
            """
            try provider.write(to: root.appendingPathComponent("OneTimeWorkRequest.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["OneTimeWorkRequest.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import androidx.work.ListenableWorker
            import androidx.work.OneTimeWorkRequest
            import androidx.work.OneTimeWorkRequestBuilder
            class RefreshWorker : ListenableWorker()
            fun request(): OneTimeWorkRequest = OneTimeWorkRequestBuilder<RefreshWorker>().setInitialDelay(12L).build()
            fun main() { println(request().label) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "RefreshWorker:12\n")
        }
    }
}
#endif
