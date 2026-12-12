@testable import CompilerCore
import Testing

struct JVMJDKImportSelectionTests {
    @Test
    func preservesDefaultExtractionWithoutReferences() {
        let plan = JVMJDKClasspath.extractionPlan(for: ["fun main() = Unit"])
        #expect(plan.patterns == [
            "glob:**/java/lang/*.class",
            "glob:**/java/math/*.class",
            "glob:**/java/util/Iterator.class",
            "glob:**/java/io/Closeable.class",
            "glob:**/java/net/URL.class",
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL"])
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
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL"])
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
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL", "java/nio/file/Path"])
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
        ])
        #expect(plan.requiredLazyClassNames == ["java/net/URL"])
    }
}
