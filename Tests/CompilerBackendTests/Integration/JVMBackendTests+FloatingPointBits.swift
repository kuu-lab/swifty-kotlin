#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownedNumericFacadePreservesNaNPayloadsForRawBitsOnly() throws {
        let own = try ownStdlibLibrary().path
        try withWorkspace { root in
            try """
            import kotlin.NumbersKt;

            public class ProbeNumberBits {
                public static void main(String[] args) {
                    float f = Float.intBitsToFloat(0x7fc12345);
                    double d = Double.longBitsToDouble(0x7ff8123456789abcL);
                    if (NumbersKt.toRawBits(f) != 0x7fc12345 || NumbersKt.toBits(f) != 0x7fc00000)
                        throw new AssertionError("Float NaN");
                    if (NumbersKt.toRawBits(d) != 0x7ff8123456789abcL || NumbersKt.toBits(d) != 0x7ff8000000000000L)
                        throw new AssertionError("Double NaN");
                    if (NumbersKt.toRawBits(-0.0f) != Integer.MIN_VALUE || NumbersKt.toBits(-0.0) != Long.MIN_VALUE)
                        throw new AssertionError("signed zero");
                }
            }
            """.write(to: root.appendingPathComponent("ProbeNumberBits.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-proc:none", "-classpath", own, "ProbeNumberBits.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let run = try java(["-Xverify:all", "-cp", root.path + ":" + own, "ProbeNumberBits"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
        }
    }
}
#endif
