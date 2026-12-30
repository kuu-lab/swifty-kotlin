#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionBuilderDSLTests {
    /// Legacy runtime entry points the `CollectionLiteralLoweringPass` rewrite
    /// substitutes.  The trailing `(` keeps `__kk_build_list` from matching
    /// `__kk_build_list_with_capacity`, and none of them match the source-backed
    /// `__kk_builder_*` helpers.  The `set` pair is kept after
    /// RF-LOWER-CALL-005 deleted that rewrite, as a guard against its return.
    private static let legacyBuilderIRCallees = [
        "@__kk_build_list(", "@__kk_build_list_with_capacity(",
        "@__kk_build_set(", "@__kk_build_set_with_capacity(",
        "@__kk_build_map(", "@__kk_build_map_with_capacity(",
    ]

    private static let allOverloadsSource = """
    fun main() {
        val listNoCapacity = buildList { add(1) }
        val listWithCapacity = buildList(4) { add(2) }
        val setNoCapacity = buildSet { add("x") }
        val setWithCapacity = buildSet(4) { add("y") }
        val mapNoCapacity = buildMap { put("k", 1) }
        val mapWithCapacity = buildMap(4) { put("k", 2) }
        println(listNoCapacity.size + listWithCapacity.size)
        println(setNoCapacity.size + setWithCapacity.size)
        println(mapNoCapacity.size + mapWithCapacity.size)
    }
    """

    private func expectNoLegacyBuilderIR(_ ir: String) {
        for legacy in Self.legacyBuilderIRCallees {
            #expect(!ir.contains(legacy), "the legacy rewrite \(legacy) must not reach codegen")
        }
    }

    private func readGeneratedIR(_ ctx: CompilationContext) throws -> String {
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let llvmPath = try #require(ctx.generatedLLVMIRPath)
        return try String(contentsOfFile: llvmPath, encoding: .utf8)
    }

    @Test
    func builderDSLAvoidsLegacyBuilderHelpersThroughStdlibArtifact() throws {
        try withTemporaryFile(contents: Self.allOverloadsSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "BuilderDSLArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            expectNoLegacyBuilderIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func builderDSLAvoidsLegacyBuilderHelpersWithStdlibFromSource() throws {
        try withTemporaryFile(contents: Self.allOverloadsSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "BuilderDSLSourceIR",
                emit: .llvmIR,
                outputPath: outputBase,
                allowDefaultStdlibLibrary: false
            )

            expectNoLegacyBuilderIR(try readGeneratedIR(ctx))
        }
    }
}
#endif

@testable import CompilerCore
import Testing

@Suite
struct CodegenBackendArrayListBuildTests {
    @Test(arguments: [0, 2])
    func buildPreservesContentsAndRejectsMutation(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            """
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

            fun main() {
                val list = ArrayList<String?>()
                list.add("first")
                list.add(null)
                val built: List<String?> = list.build()
                println(built.size)
                println(built[0])
                println(built[1])
                try {
                    list.add("late")
                    println("add accepted")
                } catch (e: UnsupportedOperationException) {
                    println("add rejected")
                }
                try {
                    list[0] = "changed"
                    println("set accepted")
                } catch (e: UnsupportedOperationException) {
                    println("set rejected")
                }
                try {
                    list.removeAt(0)
                    println("remove accepted")
                } catch (e: UnsupportedOperationException) {
                    println("remove rejected")
                }
                try {
                    list.clear()
                    println("clear accepted")
                } catch (e: UnsupportedOperationException) {
                    println("clear rejected")
                }
                try {
                    list.add(0, "late")
                    println("indexed add accepted")
                } catch (e: UnsupportedOperationException) {
                    println("indexed add rejected")
                }
                try {
                    list.addAll(emptyList<String?>())
                    println("bulk add accepted")
                } catch (e: UnsupportedOperationException) {
                    println("bulk add rejected")
                }
                try {
                    list.addAll(0, emptyList<String?>())
                    println("indexed bulk add accepted")
                } catch (e: UnsupportedOperationException) {
                    println("indexed bulk add rejected")
                }
                try {
                    list.remove("absent")
                    println("remove value accepted")
                } catch (e: UnsupportedOperationException) {
                    println("remove value rejected")
                }
                try {
                    list.remove("first")
                    println("remove present accepted")
                } catch (e: UnsupportedOperationException) {
                    println("remove present rejected")
                }
                try {
                    list.remove(null)
                    println("remove null accepted")
                } catch (e: UnsupportedOperationException) {
                    println("remove null rejected")
                }
                try {
                    list.removeAll(emptyList<String?>())
                    println("bulk remove accepted")
                } catch (e: UnsupportedOperationException) {
                    println("bulk remove rejected")
                }
                try {
                    list.retainAll(listOf("first", null))
                    println("retain accepted")
                } catch (e: UnsupportedOperationException) {
                    println("retain rejected")
                }
                try {
                    list.build()
                    println("second build accepted")
                } catch (e: UnsupportedOperationException) {
                    println("second build rejected")
                }
                println(built.size)
                println(built[0])
                println(built[1])
            }
            """,
            moduleName: "ArrayListInternalBuild",
            expected: "2\nfirst\nnull\nadd rejected\nset rejected\nremove rejected\nclear rejected\n"
                + "indexed add rejected\nbulk add rejected\nindexed bulk add rejected\nremove value rejected\n"
                + "remove present rejected\nremove null rejected\n"
                + "bulk remove rejected\nretain rejected\nsecond build rejected\n2\nfirst\nnull\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func buildFreezesEmptyArrayList(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            """
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

            fun main() {
                val list = ArrayList<Int>()
                val built = list.build()
                println(built.size)
                try {
                    list.add(1)
                    println("accepted")
                } catch (e: UnsupportedOperationException) {
                    println("rejected")
                }
                println(built.size)
            }
            """,
            moduleName: "ArrayListEmptyBuild",
            expected: "0\nrejected\n0\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [(true, 0), (true, 2)])
    func capacityHintsPreserveContentsAndMutability(allowDefaultStdlibLibrary: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            """
            @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

            fun main() {
                val list = ArrayList<Int>()
                list.trimToSize()
                list.ensureCapacity(-1)
                list.add(10)
                list.add(20)
                for (capacity in listOf(Int.MIN_VALUE, -1, 0, 1, 2, 8, 1024)) {
                    list.ensureCapacity(capacity)
                    list.trimToSize()
                    println(list.size)
                    println(list[0])
                    println(list[1])
                }
                list.add(30)
                println(list.size)
                println(list[2])
                list.removeAt(0)
                list.trimToSize()
                println(list.size)
                println(list[0])
                val built = list.build()
                for (capacity in listOf(Int.MIN_VALUE, -1, 0, 1, 2, 8, 1024)) {
                    list.ensureCapacity(capacity)
                    list.trimToSize()
                }
                println(built.size)
                println(built[0])
                println(built[1])
            }
            """,
            moduleName: "ArrayListCapacityMembers",
            expected: String(repeating: "2\n10\n20\n", count: 7) + "3\n30\n2\n20\n2\n20\n30\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendFrozenListAliasTests {
    private static let mutations: [(String, String, String)] = [
        ("MutableList<String>", "root", "target.add(\"c\")"),
        ("MutableList<String>", "root", "target.remove(\"a\")"),
        ("MutableList<String>", "root", "target.clear()"),
        ("MutableCollection<String>", "root", "target.add(\"c\")"),
        ("MutableCollection<String>", "root", "target.remove(\"a\")"),
        ("MutableCollection<String>", "root", "target.clear()"),
        ("MutableIterator<String>", "root.iterator()", "target.remove()"),
        ("MutableList<String>", "root.subList(0, 1)", "target.clear()"),
        ("MutableList<String>", "root.subList(0, 1)", "target.set(0, \"c\")"),
        ("MutableList<String>", "root", "target.remove(\"missing\")"),
        ("MutableCollection<String>", "root", "target.remove(\"missing\")"),
        ("MutableList<String>", "root", "target.addAll(emptyList<String>())"),
        ("MutableCollection<String>", "root", "target.addAll(emptyList<String>())"),
        ("MutableList<String>", "root", "target.removeAll(emptyList<String>())"),
        ("MutableCollection<String>", "root", "target.removeAll(emptyList<String>())"),
        ("MutableList<String>", "root", "target.retainAll(listOf(\"a\", \"b\"))"),
        ("MutableCollection<String>", "root", "target.retainAll(listOf(\"a\", \"b\"))"),
        ("MutableList<String>", "root", "target.add(0, \"c\")"),
        ("MutableList<String>", "root", "target.addAll(0, emptyList<String>())"),
        ("MutableList<String>", "root", "target.removeAt(0)"),
        ("MutableList<String>", "root", "target.set(0, \"c\")"),
        ("MutableListIterator<String>", "root.listIterator()", "target.set(\"c\")"),
        ("MutableListIterator<String>", "root.listIterator(0)", "target.add(\"c\")"),
        ("MutableList<String>", "root.subList(0, 2).subList(0, 1)", "target.clear()"),
        ("MutableList<String>", "root.asReversed()", "target.clear()"),
        ("MutableList<String>", "root.asReversed().subList(0, 1)", "target.set(0, \"c\")"),
        ("MutableIterator<String>", "root.subList(0, 1).iterator()", "target.remove()"),
        ("MutableListIterator<String>", "root.asReversed().listIterator(0)", "target.set(\"c\")"),
        ("MutableList<String>", "root.subList(0, 0)", "target.clear()"),
    ]

    @Test(arguments: [1, 2])
    func frozenAliasesThrow(mode: Int) throws {
        var functions: [String] = []
        for (index, mutation) in Self.mutations.enumerated() {
            let (type, target, action) = mutation
            let next = type.contains("Iterator") ? "target.next()" : ""
            functions.append("""
            fun mutate\(index)(target: \(type)) {
                println("entered:\(index)")
                \(action)
            }
            fun case\(index)() {
                val root = ArrayList<String>()
                root.add("a")
                root.add("b")
                val target = \(target)
                \(next)
                val built = root.build()
                try {
                    mutate\(index)(target)
                    println("accepted")
                } catch (e: IllegalStateException) {
                    println("wrong exception")
                } catch (e: UnsupportedOperationException) {
                    println("rejected")
                }
                println(built.size)
                println(built[0])
                println(built[1])
            }
            """)
        }
        let source = "@file:Suppress(\"INVISIBLE_MEMBER\", \"INVISIBLE_REFERENCE\")\n"
            + functions.joined(separator: "\n")
            + "\nfun main() {\n"
            + Self.mutations.indices.map { "case\($0)()" }.joined(separator: "\n")
            + "\n}\n"
        let expected = Self.mutations.indices.map { "entered:\($0)\nrejected\n2\na\nb\n" }.joined()
        try assertKotlinExecutableOutput(
            source,
            moduleName: "FrozenListAliases",
            expected: expected,
            optLevel: mode == 2 ? .O2 : .O0,
            allowDefaultStdlibLibrary: mode != 0,
            requireNoDiagnosticErrors: true
        )
    }
}

@Suite
struct CanonicalBuilderReceiverOwnershipTests {
    @Test(arguments: ["fixedSource", "fixedArtifact", "genericSource", "genericArtifact",
                      "canonicalSource", "canonicalArtifact"])
    func homonymousReceiversUseOnlyTheirOrdinaryGenericConstraints(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let fixed = mode.hasPrefix("fixed")
        let canonical = mode.hasPrefix("canonical")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("BuilderOwners.kklib")
        let builders = """
            fun <T> gather(block: MutableList<T>.()->Unit): T = null as T
            fun <T> gatherSet(block: MutableSet<T>.()->Unit): T = null as T
            fun <K,V> gatherMap(block: MutableMap<K,V>.()->Unit): K = null as K
            """
        let declarations = canonical ? [
            ("/virtual/canonical-collections.kt", """
                package kotlin.collections
                interface MutableSet<T> { fun add(value: T): Boolean }
                interface MutableMap<K,V> { fun put(key: K,value: V): V? }
                """),
            ("/virtual/canonical-builders.kt", "package provider\n" + builders),
        ] : [("/virtual/foreign-builders.kt", """
            package provider
            class MutableList<T> { fun add(value: \(fixed ? "Int" : "T")) {} }
            class MutableSet<T> { fun add(value: \(fixed ? "Int" : "T")) {} }
            class MutableMap<K,V> { fun put(key: \(fixed ? "Int" : "K"),value: \(fixed ? "String" : "V")) {} }
            """ + "\n" + builders)]
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: declarations.map(\.0),
                moduleName: "BuilderOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, source) in declarations {
                _ = producer.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        func context(_ source: String) -> CompilationContext {
            let path = "/virtual/builder-consumer.kt"
            let all = (imported ? [] : declarations) + [(path, """
                package client
                import provider.gather
                import provider.gatherSet
                import provider.gatherMap

                """ + source)]
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: all.map(\.0),
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, contents) in all {
                _ = ctx.sourceManager.addFile(path: path, contents: Data(contents.utf8))
            }
            return ctx
        }
        let good = context(fixed ? """
            fun explicitList(): String = gather<String> { add(1) }
            fun explicitSet(): String = gatherSet<String> { add(1) }
            fun explicitMap(): String = gatherMap<String,Int> { put(1,"x") }
            fun expectedList(): String = gather { add(1) }
            fun expectedSet(): String = gatherSet { add(1) }
            """ : """
            fun inferredList() = gather { add("x") }
            fun inferredSet() = gatherSet { add("x") }
            fun inferredMap() = gatherMap { put("x",1) }
            fun verifyList(): String = inferredList()
            fun verifySet(): String = inferredSet()
            fun verifyMap(): String = inferredMap()
            """)
        try CompilerTestSupport.runSema(good)
        try #require(!good.diagnostics.hasError, "\(good.diagnostics.diagnostics)")
        let sema = try #require(good.sema)
        var checked = 0
        for (expr, binding) in sema.bindings.callBindings {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.first == good.interner.intern("provider"),
                  ["gather", "gatherSet", "gatherMap"].contains(good.interner.resolve(symbol.name))
            else { continue }
            let expected = good.interner.resolve(symbol.name) == "gatherMap"
                ? [sema.types.stringType, sema.types.intType] : [sema.types.stringType]
            #expect(binding.substitutedTypeArguments == expected)
            #expect(sema.bindings.exprType(for: expr) == sema.types.stringType)
            checked += 1
        }
        #expect(checked == (fixed ? 5 : 3))
        if fixed {
            let bad = context("""
                fun badList() = gather { add(1) }
                fun badSet() = gatherSet { add(1) }
                fun badMap() = gatherMap { put(1, "x") }
                """)
            try CompilerTestSupport.runSema(bad)
            #expect(bad.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
                == Array(repeating: "KSWIFTK-SEMA-INFER", count: 3))
        }
    }
}
