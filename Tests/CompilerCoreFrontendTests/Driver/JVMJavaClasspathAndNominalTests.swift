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

struct JVMJavaAncestryTests {
    private func info(_ name: String, _ superclass: String? = nil, _ interfaces: [String] = []) -> JVMClassInfo {
        JVMClassInfo(name: name, flags: 1, superclass: superclass, interfaces: interfaces, methods: [])
    }

    @Test
    func acceptsMissingTargetFilesButNotMissingIntermediates() {
        let ancestry = JVMClasspathIndex.JavaAncestry([:])
        #expect(ancestry.parents(of: info("java/lang/Number")).isEmpty)
        #expect(ancestry.parents(of: info("A", "missing", ["java/lang/IterableX"])).isEmpty)
        #expect(ancestry.parents(of: info("B", "java/lang/Number", ["java/lang/Iterable"])) == [.number, .iterable])
    }

    @Test
    func startsAtProjectedParentsAndFollowsOriginalEdgesThroughCycles() {
        let ancestry = JVMClasspathIndex.JavaAncestry([
            "A": info("A", "java/lang/Number"),
            "B": info("B", "C", ["java/lang/CharSequence", "C"]),
            "C": info("C", "B", ["java/lang/Appendable"]),
            "D": info("D", "D"),
            "java/lang/CharSequence": info("java/lang/CharSequence", nil, ["java/lang/Iterable"]),
        ])
        #expect(ancestry.parents(of: info("A", "B", ["C"])) == [.charSequence, .appendable, .iterable])
        #expect(ancestry.parents(of: info("B", "A")) == [.number])
        #expect(ancestry.parents(of: info("D", "D")).isEmpty)
    }

    @Test
    func handlesLongChainsWithoutRecursion() {
        var hierarchy = ["0": info("0", "java/lang/Number")]
        for n in 1...10000 {
            hierarchy[String(n)] = info(String(n), String(n - 1))
        }
        let ancestry = JVMClasspathIndex.JavaAncestry(hierarchy)
        #expect(ancestry.parents(of: info("Leaf", "10000")) == [.number])
    }

    @Test
    func acceptsMoreIsolatedNodesThanInputWords() {
        var hierarchy: [String: JVMClassInfo] = [:]
        for n in 0..<256 {
            hierarchy[String(n)] = info(String(n), "unresolved")
        }
        let ancestry = JVMClasspathIndex.JavaAncestry(hierarchy)
        #expect(ancestry.parents(of: info("Leaf", "255")).isEmpty)
    }

}

struct JVMJavaToKotlinClassMapTests {
    private let map = LeanJVMJavaToKotlinClassMap.shared

    @Test
    func mappedTypesUseStarProjectionsForGenericKotlinCounterparts() {
        #expect(map.mappedTypes.count == 31)
        #expect(map.mappedTypes["java/util/Map$Entry"] == "kotlin.collections.Map.Entry<*, *>")
        #expect(map.mappedTypes["java/lang/Integer"] == "kotlin.Int")
        #expect(map.mappedTypes["java/util/SequencedCollection"] == "kotlin.collections.Collection<*>")
        #expect(map.mappedTypes["java/lang/String"] == nil)
        #expect(map.mappedTypes["java/lang/Void"] == nil)
    }

    @Test
    func referenceTypesCoverStringObjectContinuationAndClass() {
        #expect(map.referenceTypes["java/lang/String"] == "kotlin.String")
        #expect(map.referenceTypes["java/lang/Object"] == "kotlin.Any")
        #expect(map.referenceTypes["kotlin/coroutines/Continuation"] == "kotlin.coroutines.Continuation<*>")
        #expect(map.referenceTypes["java/lang/Class"] == "java.lang.Class<*>")
        #expect(map.referenceTypes["java/lang/Comparable"] == "kotlin.Comparable<*>")
        #expect(map.referenceTypes["java/util/ArrayList"] == nil)
    }

    @Test
    func onlyMappedJavaLangExceptionsCollapseToKotlinTypealiases() {
        #expect(map.javaLangExceptions.count == 17)
        #expect(map.javaLangExceptions.contains("java/lang/IllegalStateException"))
        #expect(!map.javaLangExceptions.contains("java/util/NoSuchElementException"))
        #expect(map.mappedExceptions == [
            "java/lang/Throwable": "kotlin.Throwable",
            "java/lang/Exception": "kotlin.Exception",
            "java/lang/RuntimeException": "kotlin.RuntimeException",
            "java/lang/Error": "kotlin.Error",
            "java/lang/AssertionError": "kotlin.AssertionError",
        ])
        #expect(JVMClasspathIndex.exceptionNames.contains("IllegalStateException"))
    }

    @Test
    func supertypesKeepErasedNamesUnlessFixedOrCovered() {
        #expect(map.supertypes["java/lang/Object"] == .fixed("kotlin.Any"))
        #expect(map.supertypes["java/lang/String"] == .fixed("kotlin.String"))
        #expect(map.supertypes["java/lang/Enum"] == .blocked)
        #expect(map.supertypes["java/lang/Record"] == .blocked)
        #expect(map.supertypes["java/lang/RuntimeException"] == .fixed("kotlin.RuntimeException"))
        #expect(map.supertypes["java/lang/Comparable"] == .whenCovered("kotlin.Comparable"))
        #expect(map.supertypes["java/util/Map"] == .whenCovered("kotlin.collections.Map"))
        #expect(map.supertypes["java/lang/IllegalStateException"] == nil)
        #expect(map.supertypes["java/lang/Class"] == nil)
    }

    @Test
    func signatureBasesDropStarProjections() {
        #expect(map.signatureBases["java/lang/Comparable"] == "kotlin.Comparable")
        #expect(map.signatureBases["java/util/Map$Entry"] == "kotlin.collections.Map.Entry")
        #expect(map.signatureBases["java/lang/Object"] == "kotlin.Any")
        #expect(map.signatureBases["java/lang/Class"] == nil)
    }

    @Test
    func annotationElementsRenderJavaClassAsKClass() {
        #expect(map.annotationTypes == ["java/lang/Class": "kotlin.reflect.KClass<*>"])
    }

    @Test
    func descriptorsMapPrimitivesAndTheirArrays() {
        #expect(map.primitiveTypes["I"] == "kotlin.Int")
        #expect(map.primitiveTypes["V"] == "kotlin.Unit")
        #expect(map.primitiveArrayTypes["I"] == "kotlin.IntArray")
        #expect(map.primitiveArrayTypes["V"] == nil)
        #expect(map.descriptors["V"]?.tags.contains(.void) == true)
        #expect(map.descriptors["Z"]?.tags.contains(.void) == false)
        #expect(map.primitiveArraysOfKotlinTypes["kotlin.Boolean"] == "kotlin.BooleanArray")
        #expect(map.primitiveArraysOfKotlinTypes["kotlin.Unit"] == nil)
        #expect(JVMClasspathIndex.primitiveArrays == [
            "IntArray": .int, "LongArray": .long, "FloatArray": .float, "DoubleArray": .double,
            "BooleanArray": .boolean, "ByteArray": .byte, "ShortArray": .short, "CharArray": .char,
        ])
    }
}
