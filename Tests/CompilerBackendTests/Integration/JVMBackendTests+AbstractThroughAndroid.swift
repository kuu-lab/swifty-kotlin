#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func abstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers() throws {
        try runRuntimeParity("""
        private class ProbeSet<E>(private val elements: List<E>): AbstractSet<E>() {
            override val size: Int get() = elements.size
            override fun iterator(): Iterator<E> = elements.iterator()
        }
        fun main() {
            val ordered = ProbeSet(listOf(1, 2, 3))
            val reordered = ProbeSet(listOf(3, 1, 2))
            val differentSize = ProbeSet(listOf(1, 2))
            val differentElements = ProbeSet(listOf(1, 2, 4))
            val withNull = ProbeSet(listOf<String?>(null, "a"))
            println(ordered == reordered); println(ordered.equals(reordered))
            println(ordered == differentSize); println(ordered == differentElements)
            println((ordered as Any) == listOf(1, 2, 3)); println(ordered.equals(null))
            println(ordered.hashCode() == reordered.hashCode())
            println(withNull.hashCode() == "a".hashCode())
            val set: Set<Int> = ordered
            println(set.size); println(set.contains(2)); println(set.toList().size)
            val erased: Any = ordered
            println(erased is Set<*>); println(erased is Collection<*>)
            println(erased is MutableSet<*>); println((erased as? MutableSet<Int>) == null)
            try { erased as MutableSet<Int>; println("bad") }
            catch (failure: ClassCastException) { println("readonly") }
        }
        """, expected: "true\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\n3\ntrue\n3\ntrue\ntrue\nfalse\ntrue\nreadonly\n", mode: .jvmClass)
        
    }
}

extension JVMBackendTests {
    @Test
    func abstractSetContainsAllUsesInheritedAndOverriddenImplementations() throws {
        try runRuntimeParity("""
        private open class ProbeSet(private val elements: List<Int>): AbstractSet<Int>() {
            override val size: Int get() = elements.size
            override fun iterator(): Iterator<Int> = elements.iterator()
            fun containsTwoViaImplicitReceiver(): Boolean = containsAll(listOf(2))
        }
        private class RejectingSet: ProbeSet(listOf(1, 2, 3)) {
            override fun containsAll(elements: Collection<Int>): Boolean = false
        }
        fun main() {
            val concrete = ProbeSet(listOf(1, 2, 3))
            val erased: AbstractSet<Int> = concrete
            val interfaceView: Set<Int> = concrete
            val overridden: AbstractSet<Int> = RejectingSet()
            println(concrete.containsAll(listOf(2, 2)))
            println(erased.containsAll(listOf(4)))
            println(interfaceView.containsAll(emptyList<Int>()))
            println(overridden.containsAll(listOf(2)))
            println(concrete.containsTwoViaImplicitReceiver())
            println((overridden as RejectingSet).containsTwoViaImplicitReceiver())
        }
        """, expected: "true\nfalse\ntrue\nfalse\ntrue\nfalse\n", mode: .jvmClass)
    }
}

extension JVMBackendTests {
    @Test
    func ownStdlibAlsoPreservesReceiverAndNonLocalReturns() throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        var calls = 0
        fun source(): String { calls++; return "value" }
        fun returned(): Int { 7.also { return it + 1 }; return 0 }
        fun main() {
            val value = source().also { println(it) }.also { println(it.length) }
            println(value)
            println(calls)
            val empty: String? = null
            println(empty.also { println(it == null) } == null)
            println(returned())
            val callback: (Int) -> Unit = { println(it * 2) }
            println(9.also(callback))
        }
        """,
            expected: "value\n5\nvalue\n1\ntrue\ntrue\n8\n18\n9\n",
            mode: .jvmClass,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test
    func androidClasspathUsesMutableResourceFieldsAndEnumSupertypes() throws {
        let info = JVMClassInfo(name: "Resources$raw", flags: 0x31, superclass: "java/lang/Object", interfaces: [], methods: [])
        #expect(info.isRuntimeStaticField(JVMForeignField(name: "agenda", descriptor: "I", access: 9, constantValue: .int(0))))
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api;
            public final class Resources {
                public interface Period { int number(); }
                public enum Day implements Period {
                    FIRST, SECOND;
                    public int number() { return ordinal() + 1; }
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Resources.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["-d", classes.path, "Resources.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.Resources.Day
            import api.Resources.Period
            import java.util.Locale
            fun index(period: Period): Int = period.number()
            fun main() {
                println(index(Day.SECOND))
                println(Locale.forLanguageTag("ja-JP").language)
            }
            """
            let classpath = [classes.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "2\nja\n")
        }
    }
}
#endif
