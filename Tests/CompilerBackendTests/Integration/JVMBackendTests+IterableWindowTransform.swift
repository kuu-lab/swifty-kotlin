#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownStdlibIterableWindowTransformMatchesKotlinAccessOrder() throws {
        let official = try m11Runtime().components(separatedBy: ":")
        let own = try ownStdlibLibrary()
        let source = """
        fun windows(input: Iterable<Int>, size: Int, step: Int, partial: Boolean, f: (List<Int>) -> String): List<String> =
            input.windowed(size, step, partial, f)

        fun named(input: Iterable<Int>, size: Int, step: Int, partial: Boolean, f: (List<Int>) -> String): List<String> =
            input.windowed(size = size, step = step, partialWindows = partial, transform = f)

        fun defaults(input: Iterable<Int>, size: Int, f: (List<Int>) -> String): List<String> =
            input.windowed(size, transform = f)

        fun main() {
            val source: Iterable<Int> = listOf(1, 2, 3, 4, 5)
            val lengths: List<Int> = source.windowed(3, 2, true) { it.size }
            println(lengths)
            println(source.windowed(3, 2, true))
            println(source.chunked(2))
            println(source.chunked(2) { it.size })
        }
        """
        // Read the ephemeral window only inside transform. Repeated indexed reads,
        // first and last hasNext calls and early exits are observable by the caller.
        let trace = """
        import java.util.*;
        import kotlin.jvm.functions.Function1;

        public final class WindowTrace {
            static final StringBuilder log = new StringBuilder();
            static class Indexed extends AbstractList<Integer> implements RandomAccess {
                public int size() { log.append("s"); return 5; }
                public Integer get(int i) { log.append("g").append(i); return i; }
                public Iterator<Integer> iterator() { throw new AssertionError("unexpected iteration"); }
            }
            static Iterable<Integer> streamed(int n) {
                return () -> {
                    log.append("i");
                    return new Iterator<Integer>() {
                        int next;
                        public boolean hasNext() { log.append(next < n ? "h" : "e"); return next < n; }
                        public Integer next() { log.append("n").append(next); return next++; }
                    };
                };
            }
            static void check(Iterable<Integer> source, int size, int step, int stop, int mode) {
                log.setLength(0);
                int[] calls = {0};
                Function1<List<Integer>, String> transform = window -> {
                    log.append("w").append(window.size());
                    if (++calls[0] == stop) throw new IllegalStateException("stop");
                    return window.get(0) + ":" + window.get(window.size() - 1) + ":" + window.get(0);
                };
                try {
                    List<String> result = mode == 0 ? WindowsKt.windows(source, size, step, true, transform)
                        : mode == 1 ? WindowsKt.named(source, size, step, true, transform)
                        : WindowsKt.defaults(source, size, transform);
                    System.out.println(result + " " + log);
                } catch (IllegalArgumentException | IllegalStateException e) {
                    System.out.println(log + " " + e);
                }
            }
            public static void main(String[] args) {
                check(new Indexed(), 3, 2, 0, 0);
                check(new Indexed(), 2, Integer.MAX_VALUE, 0, 1);
                check(streamed(5), 4, 2, 0, 0);
                check(streamed(7), 2, 3, 0, 1);
                check(streamed(0), 1, 1, 0, 0);
                check(streamed(3), Integer.MAX_VALUE, 1, 0, 0);
                check(streamed(5), 3, 1, 0, 2);
                check(new Indexed(), 0, 0, 0, 1);
                check(streamed(1), 1, -1, 0, 0);
                check(new Indexed(), 3, 1, 2, 2);
                check(streamed(7), 3, 2, 2, 0);
            }
        }
        """
        try withWorkspace { root in
            let reference = root.appendingPathComponent("reference.jar")
            let driver = root.appendingPathComponent("WindowTrace.java")
            try source.write(to: root.appendingPathComponent("Windows.kt"), atomically: true, encoding: .utf8)
            try trace.write(to: driver, atomically: true, encoding: .utf8)
            let built = try jvmTool("kotlinc", ["Windows.kt", "-d", reference.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let cp = ([reference.path] + official).joined(separator: ":")
            let compiled = try javac(["-cp", cp, "-d", root.path, driver.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            func output(_ app: URL, _ runtime: [String], _ main: String) throws -> String {
                let classpath = ([root.path, app.path] + runtime).joined(separator: ":")
                let run = try java(["-Xverify:all", "-cp", classpath, main])
                try #require(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                return run.stdout
            }
            let expected = try output(reference, official, "WindowTrace")
            #expect(expected.split(separator: "\n").count == 11)
            let controls = try output(reference, official, "WindowsKt")
            func verify(_ app: URL) throws {
                let actual = try output(app, [own.path], "WindowTrace")
                #expect(actual == expected)
                let values = try output(app, [own.path], "WindowsKt")
                #expect(values == controls)
            }
            try verify(reference)
            for (index, classpath) in [official, [own.path]].enumerated() {
                for mode in [EmitMode.jvmClass, .jvmJar] {
                    let name = "consumer-\(index)" + (mode == .jvmJar ? ".jar" : "-classes")
                    let (app, status, diagnostics) = try m22Build(
                        root: root, sources: [("Windows.kt", source)], name: name, mode: mode, classpath: classpath
                    )
                    try #require(status == 0, "\(diagnostics.map(\.message))")
                    let bytecode = try javap(["-classpath", app.path, "-c", "WindowsKt"])
                    let owner = "kotlin/collections/CollectionsKt.windowed"
                    let args = "(Ljava/lang/Iterable;IIZLkotlin/jvm/functions/Function1;"
                    #expect(bytecode.stdout.contains(owner + ":" + args + ")Ljava/util/List;"))
                    #expect(bytecode.stdout.contains(owner + "$default:" + args + "ILjava/lang/Object;)Ljava/util/List;"))
                    try verify(app)
                }
            }
        }
    }

    @Test
    func iterableWindowTransformRejectsInvalidArgumentsAndResult() throws {
        let own = try ownStdlibLibrary()
        try assertJVMDiagnostics(
            """
            fun wrongResult(values: Iterable<Int>): List<String> = values.windowed(2) { it.size }
            fun wrongInput(values: Iterable<Int>): List<Int> = values.windowed(2) { item: Int -> item }
            fun missingSize(values: Iterable<Int>): List<Int> = values.windowed(transform = { it.size })
            fun wrongStep(values: Iterable<Int>): List<Int> = values.windowed(size = 2, step = "x") { it.size }
            fun wrongPartial(values: Iterable<Int>): List<Int> = values.windowed(2, partialWindows = 1) { it.size }
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-0469", count: 2),
                .error("KSWIFTK-SEMA-0025"),
                .error("KSWIFTK-SEMA-0480"),
                .error("KSWIFTK-SEMA-0473", count: 2),
            ],
            forbidICE: true,
            outputShouldBeAbsent: true,
            classpath: [own.path]
        )
    }
}
#endif
