#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charSequenceComparatorMinimumKeepsOfficialJavaSignatures() throws {
        try withWorkspace { root in
            let source = """
            import java.util.Comparator;
            import java.util.NoSuchElementException;
            import kotlin.text.StringsKt;

            public final class ComparatorMinimumJava {
                public static void main(String[] args) {
                    Comparator<Character> comparator = Comparator.naturalOrder();
                    CharSequence source = new StringBuilder("cab");
                    char minimum = StringsKt.minWithOrThrow(source, comparator);
                    Character optional = StringsKt.minWithOrNull("", comparator);
                    System.out.println(minimum);
                    System.out.println(optional);
                    try {
                        StringsKt.minWithOrThrow("", comparator);
                        throw new AssertionError("empty source returned a value");
                    } catch (NoSuchElementException expected) {
                        System.out.println("empty");
                    }
                }
            }
            """
            try source.write(to: root.appendingPathComponent("ComparatorMinimumJava.java"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            _ = try jvmTool("javac", ["-cp", official, "ComparatorMinimumJava.java"], root: root)
            for runtime in [official, own] {
                let execution = try java(["-Xverify:all", "-cp", root.path + ":" + runtime, "ComparatorMinimumJava"])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "a\nnull\nempty\n")
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}
#endif
