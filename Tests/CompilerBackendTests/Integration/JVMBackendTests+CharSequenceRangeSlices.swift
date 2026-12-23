#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charSequenceRangeSlicesKeepOfficialJavaSignatures() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.ranges.IntRange;
            import kotlin.text.StringsKt;

            public final class RangeSliceJava {
                public static void main(String[] args) {
                    CharSequence receiver = new StringBuilder("abcdef");
                    IntRange range = new IntRange(1, 3);
                    String string = StringsKt.substring(receiver, range);
                    CharSequence subsequence = StringsKt.subSequence(receiver, range);
                    System.out.println(string);
                    System.out.println(subsequence);
                }
            }
            """
            try source.write(to: root.appendingPathComponent("RangeSliceJava.java"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            _ = try jvmTool("javac", ["-cp", official, "RangeSliceJava.java"], root: root)
            for runtime in [official, own] {
                let execution = try java(["-Xverify:all", "-cp", root.path + ":" + runtime, "RangeSliceJava"])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "bcd\nbcd\n")
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}
#endif
