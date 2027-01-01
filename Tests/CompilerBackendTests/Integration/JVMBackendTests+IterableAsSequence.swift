#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownStdlibIterableAsSequenceLinksKotlinAndJavaConsumers() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let kotlin = """
            import kotlin.collections.asSequence as view
            fun <T> wrap(values: Iterable<T>): Sequence<T> = values.view()
            """
            try kotlin.write(to: root.appendingPathComponent("View.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-cp", library.path, "View.kt", "-d", "view.jar",
            ], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let consumer = """
            import java.util.Arrays;
            import java.util.Iterator;
            import kotlin.collections.CollectionsKt;
            import kotlin.sequences.Sequence;

            public class Consumer {
                public static void main(String[] args) {
                    int[] opens = {0};
                    Iterable<Integer> source = () -> Arrays.asList(++opens[0], null, 7).iterator();
                    Sequence<Number> direct = CollectionsKt.<Number>asSequence(source);
                    Sequence<Integer> wrapped = ViewKt.wrap(source);
                    System.out.println(opens[0]);
                    Iterator<Number> first = direct.iterator();
                    Iterator<Integer> second = wrapped.iterator();
                    System.out.println(first.next() + ":" + second.next() + ":" + first.next());
                    System.out.println(first.next() + ":" + direct.iterator().next());
                }
            }
            """
            try consumer.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            let classpath = root.appendingPathComponent("view.jar").path + ":" + library.path
            let linked = try jvmTool("javac", ["-cp", classpath, "Consumer.java"], root: root)
            try #require(linked.exitCode == 0, "\(linked.stderr)")
            let result = try java(["-cp", root.path + ":" + classpath, "Consumer"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "0\n1:2:null\n7:3\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
