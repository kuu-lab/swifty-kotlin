#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedReadOnlyListKeepsCovariantSubListAndPersistentMethods() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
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
}

extension JVMBackendTests {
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
