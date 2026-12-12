@testable import CompilerCore
import Testing

@Suite
struct JVMJDKPackageBoundaryTests {
    @Test(arguments: [
        ("", []),
        ("java", []),
        ("java.util", []),
        ("java.*", []),
        ("java.util.*", ["java/util"]),
        ("java.util.Map.*", ["java/util"]),
        ("java.util.Map.Entry", ["java/util"]),
        ("java.util.concurrent.atomic", ["java/util/concurrent"]),
        ("java.util.concurrent.atomic.*", ["java/util/concurrent/atomic"]),
        ("Java.Util.concurrent.Entry", ["Java/Util/concurrent"]),
        ("javax.`annotation`.processing.Generated", ["javax/annotation/processing"]),
        ("java.`util`.`Map`.*", ["java/util"]),
        ("java.util.`Étage`.nested.Entry", ["java/util"]),
        ("java.util.`E\u{0301}tage`.nested.*", ["java/util"]),
        ("java.util.`échelle`.`中`.Entry", ["java/util/échelle/中"]),
        ("java..util.``.Map.Entry", ["java/util"]),
    ] as [(String, Set<String>)])
    func preservesImportBoundaries(path: String, packages: Set<String>) {
        #expect(JVMJDKClasspath.packagePaths(for: path) == packages)
    }

    @Test
    func acceptsPathsWithMoreThanOneWordOfFlags() {
        let package = ["java", "util"] + Array(repeating: "nested", count: 70)
        let path = (package + ["Class", "NestedClass"]).joined(separator: ".")
        #expect(JVMJDKClasspath.packagePaths(for: path) == [package.joined(separator: "/")])
    }
}
