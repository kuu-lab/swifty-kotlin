@testable import CompilerCore
import Foundation
import Testing

struct JVMJDKImportSelectionTests {
    @Test
    func preservesDefaultExtractionWithoutReferences() {
        let plan = JVMJDKClasspath.extractionPlan(for: ["fun main() { println(1) }"])
        #expect(plan.patterns == [
            "glob:**/java/lang/*.class",
            "glob:**/java/math/*.class",
            "glob:**/java/util/Iterator.class",
            "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class",
            "glob:**/java/util/RandomAccess.class",
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL", "java/util/RandomAccess"])
    }

    @Test
    func resolvesBundledRandomAccessWithoutUserImports() throws {
        let input = "/virtual/RandomAccessNoImport.kt"
        let options = CompilerOptions(
            moduleName: "RandomAccessNoImport",
            inputs: [input],
            outputPath: "/virtual/random-access-no-import",
            emit: .jvmClass,
            target: .hostDefault(),
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let result = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [input: Data("fun main() { println(1) }".utf8)]
        )

        #expect(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let imports = try #require(result.context.jvmImports)
        let marker = try #require(imports.classes["java/util/RandomAccess"])
        #expect(marker.isInterface)
        #expect(result.context.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/java/util/RandomAccess.kt") != nil)
        #expect(result.context.jvmProgram != nil)
    }

    @Test
    func selectsImportedPackagesAndTheirExactRecursiveRules() {
        let plan = JVMJDKClasspath.extractionPlan(for: [
            """
            import java.time.*
            import java.util.concurrent.CompletableFuture
            import java.nio.file.Path as FilePath
            import javax.`annotation`.processing.Generated
            """,
            """
            import java.`util`.concurrent.CompletableFuture
            import java.nio.`Étage`.Nested.*
            fun reference() = java.util.concurrent.atomic.AtomicInteger()
            """,
        ])
        #expect(plan.patterns == [
            "glob:**/java/lang/*.class",
            "glob:**/java/math/*.class",
            "glob:**/java/nio/*.class",
            "glob:**/java/nio/file/*.class",
            "glob:**/java/time/*.class",
            "glob:**/java/util/*.class",
            "glob:**/java/util/concurrent/*.class",
            "glob:**/java/util/concurrent/atomic/*.class",
            "glob:**/javax/annotation/processing/*.class",
            "glob:**/java/nio/**/*.class",
            "glob:**/java/time/**/*.class",
            "glob:**/java/util/concurrent/**/*.class",
            "glob:**/java/util/Iterator.class",
            "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class",
            "glob:**/java/util/RandomAccess.class",
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL", "java/util/RandomAccess"])
    }

    @Test(arguments: [
        "import kotlin.io.Path as FilePath",
        "package kotlin.io.path",
        "import kotlin.io.path.*",
        "fun f() = kotlin.io.path.absolute()",
        "import kotlin.io.path.`é`",
    ])
    func selectsNioRecursivelyForKotlinPath(source: String) {
        let plan = JVMJDKClasspath.extractionPlan(for: [source])
        #expect(JVMJDKClasspath.usesKotlinPath(in: source))
        #expect(plan.patterns == [
            "glob:**/java/lang/*.class",
            "glob:**/java/math/*.class",
            "glob:**/java/nio/**/*.class",
            "glob:**/java/util/Iterator.class",
            "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class",
            "glob:**/java/util/RandomAccess.class",
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL", "java/nio/file/Path", "java/util/RandomAccess"])
    }

    @Test
    func keepsSubpackageAndSimilarKotlinNamesNonRecursive() {
        let source = """
        import java.nio.file.Path
        import java.time.temporal.Temporal
        import java.util.concurrent.atomic.AtomicInteger
        import kotlin.io.pathLike.Example
        """
        let plan = JVMJDKClasspath.extractionPlan(for: [source])
        #expect(!JVMJDKClasspath.usesKotlinPath(in: source))
        #expect(plan.patterns == [
            "glob:**/java/lang/*.class",
            "glob:**/java/math/*.class",
            "glob:**/java/nio/file/*.class",
            "glob:**/java/time/temporal/*.class",
            "glob:**/java/util/concurrent/atomic/*.class",
            "glob:**/kotlin/io/pathLike/*.class",
            "glob:**/java/util/Iterator.class",
            "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class",
            "glob:**/java/util/RandomAccess.class",
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL", "java/util/RandomAccess"])
    }
}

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
