#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func comparatorMaxOfCapturesTheJavaArrayElementBeforeComparison() throws {
        try withWorkspace { root in
            let spread = """
            fun spread(values: Array<Int>, comparator: Comparator<Int>): Int =
                maxOf(1, *values, comparator = comparator)
            """
            let control = try m22Build(root: root, sources: [("SpreadControl.kt", spread)], name: "own-control.jar")
            try #require(control.1 == 0, "\(control.2.map(\.message))")
            let reference = try jvmTool("kotlinc", ["SpreadControl.kt", "-d", "official-control.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let direct = """
            import java.util.Arrays;
            import java.util.Comparator;
            import kotlin.comparisons.ComparisonsKt;

            public class Alias {
                public static void main(String[] args) {
                    Integer[] alias = {2};
                    Comparator<Integer> mutate = (a, b) -> {
                        alias[0] = -3;
                        return Integer.compare(a, b);
                    };
                    System.out.println(ComparisonsKt.<Integer>maxOf(1, alias, mutate) + " " + alias[0]);
                    alias[0] = 2;
                    System.out.println(SpreadControlKt.spread(alias, mutate) + " " + alias[0]);

                    String first = new String("c");
                    String[] values = {"b", "0", new String("c"), "a"};
                    StringBuilder trace = new StringBuilder();
                    String result = ComparisonsKt.<String>maxOf("a", values, (a, b) -> {
                        trace.append(a).append(b).append(" ");
                        if (b.equals("b")) {
                            values[0] = "z";
                            values[1] = first;
                        }
                        return a.compareTo(b);
                    });
                    System.out.println(trace.toString() + (result == first) + " " + Arrays.toString(values));
                    String empty = ComparisonsKt.<String>maxOf(first, new String[0], (a, b) -> { throw new AssertionError(); });
                    System.out.println(empty == first);

                    trace.setLength(0);
                    IllegalStateException failure = new IllegalStateException();
                    try {
                        ComparisonsKt.<String>maxOf("a", values, (a, b) -> {
                            values[0] = "!";
                            trace.append(a).append(b);
                            throw failure;
                        });
                        throw new AssertionError();
                    } catch (IllegalStateException caught) {
                        System.out.println((failure == caught) + " " + trace + " " + values[0]);
                    }
                    System.out.println(ComparisonsKt.maxOf(1, new int[] {5, 3}));
                    System.out.println(ComparisonsKt.maxOf(1, 2, Comparator.reverseOrder()));
                }
            }
            """
            try direct.write(to: root.appendingPathComponent("Alias.java"), atomically: true, encoding: .utf8)
            let expected = "2 -3\n2 -3\nab bc cc ca true [z, c, c, a]\ntrue\ntrue az !\n5\n1\n"
            for (name, runtime) in [("official", try m11Runtime()), ("own", try ownStdlibLibrary().path)] {
                let classpath = name + "-control.jar:" + runtime
                let build = try jvmTool("javac", ["-proc:none", "-cp", classpath, "-d", name, "Alias.java"], root: root)
                try #require(build.exitCode == 0, "\(name) \(build.stderr)")
                let run = try jvmTool("java", ["-Xverify:all", "-cp", name + ":" + classpath, "Alias"], root: root)
                #expect(run.exitCode == 0, "\(name) \(run.stderr)")
                #expect(run.stdout == expected, "\(name)")
                #expect(run.stderr.isEmpty, "\(name)")
            }
        }
    }
}
#endif
