@testable import CompilerCore
import Foundation
import Testing

struct JVMJDKImportSelectionTests {
    @Test
    func jdkExtractionUsesUserOriginNotVirtualFileName() {
        let sources = SourceManager()
        _ = sources.addFile(path: "<kswiftk-jvm>/Authored.kt",
            contents: Data("import kotlin.io.Path".utf8), origin: .user)
        _ = sources.addFile(path: "RenamedBundled.kt",
            contents: Data("import java.time.*".utf8), origin: .residualStdlib)
        let actual = JVMJDKClasspath.extractionPlan(for: sources)
        let expected = JVMJDKClasspath.extractionPlan(for: ["import kotlin.io.Path"])
        #expect(actual.patterns == expected.patterns)
        #expect(actual.requiredLazyClassNames == expected.requiredLazyClassNames)
        #expect(actual.requiredLazyClassNames.contains("java/nio/file/Path"))
    }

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
        let markerFiles = imports.declarationFiles.filter {
            imports.sourceClassName(file: $0) == "java/util/RandomAccess"
        }
        #expect(markerFiles.count == 1)
        // java.lang.Class's authored reflection declaration references this
        // real JDK type even though the user source never names ClassLoader.
        let loader = try #require(imports.classes["java/lang/ClassLoader"])
        let loaderFiles = imports.declarationFiles.filter {
            imports.sourceClassName(file: $0) == "java/lang/ClassLoader"
        }
        #expect(loaderFiles.count == 1)
        #expect(loaderFiles.isDisjoint(with: result.context.jvmJDKPlatformDeclarationFiles))
        #expect(loader.methods.contains {
            $0.isStatic && $0.name == "getSystemClassLoader"
                && $0.descriptor == "()Ljava/lang/ClassLoader;"
        })
        #expect(loader.methods.contains {
            !$0.isStatic && $0.name == "getResource"
                && $0.descriptor == "(Ljava/lang/String;)Ljava/net/URL;"
        })
        #expect(imports.classpathStubFiles == imports.declarationFiles)
        #expect(imports.classpathStubFiles.isDisjoint(with: result.context.jvmJDKPlatformDeclarationFiles))
        let semaImports = try #require(result.context.jvmSemaImports)
        #expect(semaImports === imports)
        #expect(semaImports.classpathStubFiles == imports.declarationFiles)
        #expect(result.context.sema?.jvmClasspathStubFiles == semaImports.importedSourceFileIDs)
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
        #expect(LeanJVMJDKImportPlanning.packagePaths(for: path) == packages)
    }

    @Test
    func acceptsPathsWithMoreThanOneWordOfFlags() {
        let package = ["java", "util"] + Array(repeating: "nested", count: 70)
        let path = (package + ["Class", "NestedClass"]).joined(separator: ".")
        #expect(LeanJVMJDKImportPlanning.packagePaths(for: path) == [package.joined(separator: "/")])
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

@Suite
struct JVMJavaGenericProjectionTests {
    private func genericResult(_ signature: String, binary: String) -> String? {
        let index = JVMClasspathIndex()
        let owner = "fixture/Generic"
        index.classes[owner] = JVMClassInfo(name: owner, flags: 1, superclass: "java/lang/Object", interfaces: [], methods: [])
        let result = JVMValueType.reference(binary, nullable: false)
        var method = JVMForeignMethod(
            owner: owner, name: "read", descriptor: "()" + result.descriptor,
            parameters: [], result: result, isStatic: true, isInterface: false, isAbstract: false
        )
        method.genericSignature = signature
        return index.javaGenericTypes(method)?.result
    }

    @Test(arguments: [
        ("java/util/List", "-Ljava/lang/String;", "kotlin.collections.MutableList<in kotlin.String>"),
        ("java/util/List", "+Ljava/lang/String;", "kotlin.collections.List<out kotlin.String>"),
        ("java/util/Set", "-Ljava/lang/String;", "kotlin.collections.MutableSet<in kotlin.String>"),
        ("java/lang/Iterable", "-Ljava/lang/String;", "kotlin.collections.MutableIterable<in kotlin.String>"),
        ("java/util/Map", "-Ljava/lang/String;Ljava/lang/Integer;", "kotlin.collections.Map<in kotlin.String, kotlin.Int>"),
        ("java/util/Map", "Ljava/lang/String;-Ljava/lang/Integer;", "kotlin.collections.MutableMap<kotlin.String, in kotlin.Int>"),
        ("java/util/Map", "-Ljava/lang/String;-Ljava/lang/Integer;", "kotlin.collections.MutableMap<in kotlin.String, in kotlin.Int>"),
        ("java/util/Map", "Ljava/lang/String;Ljava/util/List<-Ljava/lang/String;>;", "kotlin.collections.Map<kotlin.String, kotlin.collections.MutableList<in kotlin.String>>"),
        ("java/lang/Class", "-Ljava/lang/String;", "java.lang.Class<in kotlin.String>"),
    ])
    func preservesLowerBoundOnlyAtCovariantPositions(binary: String, arguments: String, expected: String) {
        #expect(genericResult("()L\(binary)<\(arguments)>;", binary: binary) == expected)
    }

    @Test(arguments: [
        "()Ljava/util/List<-Ljava/lang/String;",
        "()Ljava/util/List<>;",
        "()Ljava/util/List<->;",
        "()Ljava/util/List<-Ljava/lang/String;>",
    ])
    func rejectsMalformedGenericArguments(signature: String) {
        #expect(genericResult(signature, binary: "java/util/List") == nil)
    }
}

extension JVMJDKImportSelectionTests {
    @Test
    func repeatedSourcePlansPreserveCapturesAndSinglePassOrder() {
        let sources = [
            "",
            "package fixture\nimport java.util.* // trailing\nimport javax.`annotation`.processing.Generated as Marker",
            "import java.nio.`Étage😀`.Nested.*\nfun f() = java.util.concurrent.atomic.AtomicInteger()",
            "import kotlin.io.Path as FilePath\n// java.time.Instant\nfun f() = kotlin.io.path.absolute()",
            "import java.util.* // trailing",
        ]
        #expect(JVMJDKClasspath.importedPaths(in: sources[1]) == [
            "fixture", "java.util.*", "java.util", "javax.`annotation`.processing.Generated",
        ])
        #expect(JVMJDKClasspath.importedPaths(in: sources[2]) == [
            "java.nio.`Étage😀`.Nested.*", "java.nio.`Étage😀`.Nested", "java.util.concurrent.atomic.AtomicInteger",
        ])
        #expect(JVMJDKClasspath.importedPaths(in: sources[3]) == [
            "kotlin.io.Path", "java.time.Instant", "kotlin.io.path.absolute",
        ])
        let isolated = sources.map { JVMJDKClasspath.extractionPlan(for: [$0]) }
        var visits: [Int] = []
        let lazySources = sources.indices.lazy.map { index in
            visits.append(index)
            return sources[index]
        }
        let plan = JVMJDKClasspath.extractionPlan(for: lazySources)
        #expect(visits == Array(sources.indices))
        #expect(Set(plan.patterns) == Set(isolated.flatMap(\.patterns)))
        #expect(plan.requiredLazyClassNames == Set(isolated.flatMap(\.requiredLazyClassNames)))
        #expect(plan.patterns == JVMJDKClasspath.extractionPlan(for: sources.reversed()).patterns)
        let empty = JVMJDKClasspath.extractionPlan(for: [String]())
        #expect(empty.patterns == isolated[0].patterns)
        #expect(empty.requiredLazyClassNames == isolated[0].requiredLazyClassNames)
    }
}
