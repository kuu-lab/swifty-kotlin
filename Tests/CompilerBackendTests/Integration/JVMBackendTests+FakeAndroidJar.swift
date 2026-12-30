#if canImport(Testing)
import Foundation
import Testing

extension JVMBackendTests {
    /// A stand-in `android.jar` for fake SDKs. The JVM stdlib declares
    /// BigDecimal operators and references platform RandomAccess and
    /// StringBuffer declarations that a real android.jar provides.
    func writeFakeAndroidJar(to jar: URL, root: URL) throws {
        let base = root.appendingPathComponent("fake-android-src", isDirectory: true)
        let sources = base.appendingPathComponent("java/math", isDirectory: true)
        let util = base.appendingPathComponent("java/util", isDirectory: true)
        let lang = base.appendingPathComponent("java/lang", isDirectory: true)
        let classes = root.appendingPathComponent("fake-android-classes", isDirectory: true)
        for directory in [sources, util, lang] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
        try """
        package java.math;
        public class BigDecimal {
            public static final BigDecimal ONE = null;
            public BigDecimal add(BigDecimal other) { return null; }
            public BigDecimal subtract(BigDecimal other) { return null; }
            public BigDecimal multiply(BigDecimal other) { return null; }
            public BigDecimal divide(BigDecimal other, RoundingMode mode) { return null; }
            public BigDecimal remainder(BigDecimal other) { return null; }
            public BigDecimal negate() { return null; }
        }
        """.write(to: sources.appendingPathComponent("BigDecimal.java"), atomically: true, encoding: .utf8)
        try "package java.math; public final class RoundingMode { public static final RoundingMode HALF_EVEN = null; }"
            .write(to: sources.appendingPathComponent("RoundingMode.java"), atomically: true, encoding: .utf8)
        try "package java.util; public interface RandomAccess {}"
            .write(to: util.appendingPathComponent("RandomAccess.java"), atomically: true, encoding: .utf8)
        try "package java.lang; public final class StringBuffer {}"
            .write(to: lang.appendingPathComponent("StringBuffer.java"), atomically: true, encoding: .utf8)
        let compiled = try jvmTool("javac", [
            "--patch-module", "java.base=\(base.path)", "-d", classes.path,
            sources.appendingPathComponent("BigDecimal.java").path, sources.appendingPathComponent("RoundingMode.java").path,
            util.appendingPathComponent("RandomAccess.java").path, lang.appendingPathComponent("StringBuffer.java").path,
        ], root: root)
        try #require(compiled.exitCode == 0, "\(compiled.stderr)")
        _ = try jvmTool("jar", ["cf", jar.path, "-C", classes.path, "."], root: root)
    }
}
#endif
