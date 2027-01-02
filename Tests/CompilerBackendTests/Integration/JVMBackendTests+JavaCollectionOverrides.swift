#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaCollectionsViewsRetainCapturedKeyProjections() throws {
        let source = """
            import java.util.Collections

            fun list(values: List<String>): MutableList<String> = Collections.unmodifiableList(values)
            fun set(values: Set<String>): MutableSet<String> = Collections.unmodifiableSet(values)
            fun map(values: Map<out String, Int>): MutableMap<String, Int> = Collections.unmodifiableMap(values)
            fun keys(values: MutableMap<String?, Boolean?>): MutableSet<String?> = Collections.newSetFromMap(values)
            fun upper(values: MutableMap<out String, Boolean>) = Collections.newSetFromMap(values)
            fun lower(values: MutableMap<in String, Boolean>) = Collections.newSetFromMap(values)
            fun star(values: MutableMap<*, Boolean>) = Collections.newSetFromMap(values)
            """
        try withWorkspace { root in
            let (library, exit, diagnostics) = try m22Build(
                root: root, sources: [("Views.kt", source)], name: "views", mode: .jvmClass
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let inspection = try javap(["-p", "-cp", library.path, "ViewsKt"])
            try #require(inspection.exitCode == 0, "\(inspection.stderr)")
            #expect(inspection.stdout.contains("java.util.Set<? extends java.lang.String> upper("))
            #expect(inspection.stdout.contains("java.util.Set<? super java.lang.String> lower("))
            #expect(inspection.stdout.contains("java.util.Set<? extends java.lang.Object> star("))
            let consumer = """
                import java.util.*;

                class Use {
                    public static void main(String[] args) {
                        List<String> list = new ArrayList<>();
                        List<String> view = ViewsKt.list(list);
                        list.add("one");
                        System.out.println(view.get(0));
                        try { view.add("bad"); } catch (UnsupportedOperationException e) { System.out.println("list"); }
                        System.out.println(ViewsKt.set(Set.of("two")).contains("two"));
                        System.out.println(ViewsKt.map(Map.of("three", 3)).get("three"));
                        Map<String, Boolean> map = new HashMap<>();
                        ViewsKt.keys(map).add(null);
                        System.out.println(map.get(null));
                        Set<? extends String> upper = ViewsKt.upper(new HashMap<>());
                        Set<? super String> lower = ViewsKt.lower(new HashMap<>());
                        Set<?> star = ViewsKt.star(new HashMap<>());
                        System.out.println(upper.isEmpty() && lower.add("four") && star.isEmpty());
                    }
                }
                """
            try consumer.write(to: root.appendingPathComponent("Use.java"), atomically: true, encoding: .utf8)
            let classpath = try library.path + ":" + m11Runtime()
            let compiled = try jvmTool("javac", ["-Xlint:unchecked", "-Werror", "-cp", classpath, "Use.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", root.path + ":" + classpath, "Use"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "one\nlist\ntrue\n3\ntrue\ntrue\n")
        }
        try assertJVMDiagnostics(
            """
            import java.util.Collections
            fun invalid(values: MutableMap<out String, Boolean>) = Collections.newSetFromMap<String>(values)
            """,
            code: "KSWIFTK-SEMA-0002", severity: .error
        )
    }

    @Test
    func javaUtilityPlatformReturnsPreserveNullableConditionalUpdates() throws {
        try assertJVMOutput(
            """
            import java.util.Objects
            import java.util.Properties
            import java.util.concurrent.ConcurrentHashMap
            import java.util.concurrent.ConcurrentMap
            import java.util.regex.Pattern

            fun required(p: Properties): String = p.getProperty("missing")

            fun main() {
                val props = Properties()
                println(props.setProperty("key", "value"))
                println(props.getProperty("missing") ?: "default")
                try {
                    println(required(props))
                } catch (e: NullPointerException) {
                    println("npe:get")
                }
                println(Objects.toString(null, null))
                val match = Pattern.compile("(?<first>a)?b").matcher("b")
                println(match.matches())
                println(match.group("first"))
                val map = ConcurrentHashMap<String, String>()
                val contract: ConcurrentMap<String, String> = map
                println(contract.putIfAbsent("item", "value"))
                println(map.replace("missing", "value"))
                println(map.computeIfAbsent("new") { "added" })
            }
            """,
            expected: "null\ndefault\nnpe:get\nnull\ntrue\nnull\nnull\nnull\nadded\n"
        )
        try assertJVMDiagnostics(
            """
            import java.util.concurrent.ConcurrentMap
            fun invalid(map: ConcurrentMap<String, String>): String = map.putIfAbsent("key", "value")
            """,
            code: "KSWIFTK-SEMA-0469", severity: .error
        )
    }

    @Test
    func projectedJavaCallbackHonorsItsDeclaredUpperBound() throws {
        try assertJVMOutput(
            """
            import java.util.concurrent.ConcurrentHashMap
            fun main() {
                val map = ConcurrentHashMap<String, String?>()
                println(map.computeIfAbsent("key") { null })
                println(map.computeIfAbsent("key") { "value" })
            }
            """,
            expected: "null\nvalue\n"
        )
        try assertJVMDiagnostics(
            """
            import java.util.concurrent.ConcurrentHashMap
            fun invalid(map: ConcurrentHashMap<String, String>): String = map.computeIfAbsent("key") { null }
            """,
            code: "KSWIFTK-SEMA-0469", severity: .error
        )
    }

    @Test
    func navigableCollectionsRetainEntryAndComparatorProjections() throws {
        try assertJVMOutput(
            """
            import java.util.NavigableMap
            import java.util.NavigableSet
            import java.util.SortedMap
            import java.util.SortedSet
            import java.util.TreeMap
            import java.util.TreeSet

            fun projected(map: NavigableMap<String, String>): Map.Entry<String?, String?>? = map.firstEntry()
            fun required(set: NavigableSet<String>): String = set.pollFirst()
            fun setOrder(set: SortedSet<String>): Comparator<in String?>? = set.comparator()
            fun mapOrder(map: SortedMap<String, String>): Comparator<in String?>? = map.comparator()

            fun main() {
                val set = TreeSet<String>()
                val map = TreeMap<String, String>()
                println(setOrder(set))
                println(mapOrder(map))
                println(projected(map))
                println(set.pollFirst())
                set.add("value")
                println(required(set))
                map.put("a", "one")
                println(projected(map)?.key)
            }
            """,
            expected: "null\nnull\nnull\nnull\nvalue\na\n"
        )
        try assertJVMDiagnostics(
            """
            import java.util.NavigableMap
            fun invalid(map: NavigableMap<String, String>): MutableMap.MutableEntry<Int, String>? = map.lastEntry()
            """,
            code: "KSWIFTK-SEMA-0469", severity: .error
        )
    }

    @Test
    func priorityQueueRetainsContravariantPlatformComparator() throws {
        try assertJVMOutput(
            """
            import java.util.PriorityQueue
            import java.util.Queue

            fun projected(queue: PriorityQueue<String>): Comparator<in String?>? = queue.comparator()
            fun required(queue: Queue<String>): String = queue.peek()

            fun main() {
                val queue = PriorityQueue<String>()
                println(projected(queue))
                println(queue.poll())
                queue.offer("value")
                println(required(queue))
            }
            """,
            expected: "null\nnull\nvalue\n"
        )
        try assertJVMDiagnostics(
            """
            import java.util.PriorityQueue
            fun invalid(queue: PriorityQueue<String>): Comparator<in Int>? = queue.comparator()
            """,
            code: "KSWIFTK-SEMA-0469", severity: .error
        )
    }

    @Test
    func javaCollectionSizePropertyCustomImplementation() throws {
        try withWorkspace { root in
            let javaSource = """
            package dep;
            import java.util.ArrayList;
            import java.util.Collection;
            import java.util.Iterator;
            import java.util.List;
            public class Events implements Collection<Object> {
                private final List<Object> backing = new ArrayList<Object>();
                @Override public int size() { return backing.size() + 100; }
                @Override public boolean isEmpty() { return backing.isEmpty(); }
                @Override public boolean contains(Object o) { return backing.contains(o); }
                @Override public Iterator<Object> iterator() { return backing.iterator(); }
                @Override public Object[] toArray() { return backing.toArray(); }
                @Override public <T> T[] toArray(T[] a) { return backing.toArray(a); }
                @Override public boolean add(Object o) { return backing.add(o); }
                @Override public boolean remove(Object o) { return backing.remove(o); }
                @Override public boolean containsAll(Collection<?> c) { return backing.containsAll(c); }
                @Override public boolean addAll(Collection<?> c) { return backing.addAll(c); }
                @Override public boolean removeAll(Collection<?> c) { return backing.removeAll(c); }
                @Override public boolean retainAll(Collection<?> c) { return backing.retainAll(c); }
                @Override public void clear() { backing.clear(); }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("Events.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Events.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)

            let source = """
            import dep.Events
            fun main() {
                val q = Events()
                q.add("x")
                println(q.size)
            }
            """
            let classpath = root.appendingPathComponent("deps.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: "101\n", mode: .jvmClass, classpath: [classpath], useJarLauncher: false)
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaCollectionParameterAcceptsMutableOverride() throws {
        try withWorkspace { root in
            try """
            package fixture;
            import java.util.List;
            public abstract class Listener {
                public abstract void update(List<String> values);
                public static void fire(Listener listener, List<String> values) { listener.update(values); }
            }
            """.write(to: root.appendingPathComponent("Listener.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Listener.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Listener
            class MutableListener : Listener() {
                override fun update(values: MutableList<String>) { values.add("callback") }
            }
            fun main() {
                val values = java.util.ArrayList<String>()
                values.add("first")
                Listener.fire(MutableListener(), values)
                println(values.size)
                println(values[1])
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [classes], expected: "2\ncallback\n")

            let rejected = """
            import fixture.Listener
            class Wrong : Listener() {
                override fun update(values: MutableList<Int>) {}
            }
            """
            let (_, status, errors) = try m22Build(root: root, sources: [("Wrong.kt", rejected)], name: "wrong.jar", classpath: [classes])
            #expect(status != 0)
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING" })
        }
    }
}
#endif
