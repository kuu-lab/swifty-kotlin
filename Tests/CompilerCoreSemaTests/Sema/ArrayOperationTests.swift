@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayDequeCollectionConformanceTests {
    @Test
    func runtimeConstructorsRegisterSuperclassDispatch() throws {
        let source = """
        fun empty(): ArrayDeque<Int> = ArrayDeque<Int>()
        fun capacity(): ArrayDeque<Int> = ArrayDeque<Int>(8)
        fun copy(values: Collection<Int>): ArrayDeque<Int> = ArrayDeque<Int>(values)
        """
        let ctx = try kirContext(from: source, emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        for name in ["empty", "capacity", "copy"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = extractCallees(from: body, interner: ctx.interner)
            #expect(!calls.contains(runtimeABIName(.objectNew)))
        }
    }

    @Test
    func toCollectionDestinationInfersElementTypeFromReceiver() throws {
        let source = """
        fun destinations() {
            val deque: ArrayDeque<Int> = listOf(1, 2).toCollection(ArrayDeque())
            val capacity: ArrayDeque<Int> = listOf(1, 2).toCollection(ArrayDeque(4))
            val list: MutableList<Int> = listOf(1, 2).toCollection(mutableListOf())
            val arrayList: MutableList<Int> = listOf(1, 2).toCollection(ArrayList())
            val set: MutableSet<Int> = listOf(1, 2).toCollection(mutableSetOf())
            val chars: ArrayDeque<Char> = "ab".toCollection(ArrayDeque())
            val fromSequence = sequenceOf(1, 2).toCollection(ArrayDeque())
            fromSequence.add(3)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected toCollection destinations to infer cleanly, got: \(errors)")
    }

    @Test
    func hierarchyAndCollectionExtensionsPreserveElementTypes() throws {
        let source = """
        fun <T> copy(values: Iterable<T>): List<T> = values.toList()
        fun inspect(d: ArrayDeque<Int>) {
            val l: List<Int> = d
            val m: MutableList<Int> = d
            val c: Collection<Int> = d
            val i: Iterable<Int> = d
            val a: AbstractMutableList<Int> = d
            val next: Int = d.iterator().next()
            val mapped: List<Int> = d.map { it * 2 }
            val filtered: List<Int> = d.filter { it > 0 }
            val element: Int = d.elementAt(0)
            val nullable: Int? = d.getOrNull(9)
            val fallback: Int = d.getOrElse(9) { 42 }
            val total: Int = d.sum()
            val copied: List<Int> = copy(d)
            d.iterator().remove()
            d.listIterator(1).set(3)
            d.subList(0, 1).add(4)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected ArrayDeque collection conformance, got: \(errors)")
        let sema = try #require(ctx.sema)
        let collections = ["kotlin", "collections"].map(ctx.interner.intern)
        let deque = try #require(sema.symbols.lookup(fqName: collections + [ctx.interner.intern("ArrayDeque")]))
        let base = try #require(sema.symbols.lookup(fqName: collections + [ctx.interner.intern("AbstractMutableList")]))
        #expect(sema.symbols.directSupertypes(for: deque).contains(base))
        #expect(sema.symbols.supertypeTypeArgs(for: deque, supertype: base).count == 1)
        #expect(sema.types.nominalTypeParameterVariances(for: deque) == [.invariant])
        let info = try #require(sema.symbols.symbol(deque))
        #expect(!info.flags.contains(.synthetic))
        for member in ["iterator", "subList"] {
            _ = try #require(sema.symbols.lookup(fqName: collections + [ctx.interner.intern("ArrayDeque"), ctx.interner.intern(member)]))
        }
    }
}

@Suite
struct ArrayListBuildOwnershipTests {
    @Test(arguments: [false, true])
    func buildIsPublishedInternalOnArrayListOwner(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        fun probe(list: ArrayList<Int>): List<Int> = list.build()
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ownerFQName = ["kotlin", "collections", "ArrayList"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: ownerFQName))
        let members = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("build")])
        #expect(members.count == 1)
        let build = try #require(members.first)
        let symbol = try #require(sema.symbols.symbol(build))
        #expect(sema.symbols.parentSymbol(for: build) == owner)
        #expect(symbol.visibility == .internal)
        #expect(sema.symbols.functionSignature(for: build)?.parameterTypes.isEmpty == true)
        #expect(sema.symbols.annotations(for: build).contains {
            KnownCompilerAnnotation.publishedApi.matches($0.annotationFQName)
        })

        if allowDefaultStdlibLibrary {
            #expect(ctx.options.stdlibLibraryPath != nil)
            #expect(symbol.flags.contains(.importedLibrary))
        } else {
            #expect(!symbol.flags.contains(.synthetic))
            let file = try #require(sema.symbols.sourceFileID(for: build))
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/ArrayList/ArrayList.kt")
            #expect(sema.symbols.isSourceBackedSymbol(build))
            #expect(sema.symbols.externalLinkName(for: build) == nil)
        }

        let call = try #require(firstExprID(in: ast) { exprID, expr in
            guard case let .memberCall(_, name, _, _, _) = expr,
                  name == symbol.name,
                  let range = ast.arena.exprRange(exprID)
            else { return false }
            return ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
        })
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == build)
    }

    @Test
    func buildIsNotPublicClientAPI() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: "fun probe(list: ArrayList<Int>): List<Int> = list.build()",
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" })
    }
}

@Suite
struct ArrayListSubclassTests {
    private func makeContext(source: String, useArtifact: Bool) throws -> CompilationContext {
        let artifact: String?
        if useArtifact {
            TestStdlibCache.shared.prepare()
            artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        } else {
            artifact = nil
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func arrayListCanBeSubclassed() throws {
        let source = """
        class Deck : ArrayList<String>()
        class CapacityDeck(cap: Int) : ArrayList<String>(cap)
        class CopyDeck(items: Collection<String>) : ArrayList<String>(items)

        open class BaseList : ArrayList<Int>() {
            override fun add(element: Int): Boolean {
                return super.add(element)
            }
        }

        class DerivedList : BaseList()
        """
        let ctx = try makeContext(source: source, useArtifact: true)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics with useArtifact=\(true): \(errors)")
    }
}

@Suite
struct ArraySortByUserExtensionTests {
    @Test
    func userArraySortByExtensionTakesPrecedence() throws {
        let ctx = try semaContext(from: """
        fun Array<out Int>.sortBy(selector: (Int) -> Int?) {}
        fun probe(values: Array<out Int>) { values.sortBy { it } }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "sortBy",
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["sortBy"])
            count += 1
        }
        #expect(count == 1)
    }
    @Test
    func arraySortByUsesDefaultImportWhenNearerExtensionDoesNotAcceptLabel() throws {
        let ctx = try semaContext(from: """
        fun Array<out Int>.sortBy(localSelector: (Int) -> Int?) {}
        fun probe(values: Array<out Int>) { values.sortBy(selector = { it }) }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sortBy", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        let candidate = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(candidate))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "sortBy"])
    }

    @Test
    func arraySortByInfersNearerExtensionResultFromContext() throws {
        let ctx = try semaContext(from: """
        fun <R> Array<out Int>.sortBy(selector: (Int) -> Int?): R = error("not executed")
        fun probe(values: Array<out Int>): String = values.sortBy { it }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sortBy", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["sortBy"])
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }

    @Test
    func arraySortByReportsAmbiguityWithinNearestApplicableTier() throws {
        _ = try semaContext(from: """
        fun Array<out Int>.sortBy(selector: (Int) -> Int?, tie: Int = 0) {}
        fun Array<out Int>.sortBy(selector: (Int) -> Int?, tie: String = "") {}
        fun probe(values: Array<out Int>) { values.sortBy(selector = { value: Int -> value }) }
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: true)
    }
}

@Suite
struct ArrayMapIndexedNotNullTests {
    @Test
    func testVarargArrayMapAcceptsProjectedReceiver() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        interface HasCode { val code: Int }
        fun codesOf(vararg items: HasCode): List<Int> = items.map { it.code }
        fun projectedCodes(items: Array<out HasCode>): List<Int> = items.map { it.code }
        fun literalCodes(): List<Int> = arrayOf(object : HasCode { override val code = 1 }).map { it.code }
        """
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected vararg's projected Array receiver to resolve map: \(errors)")
    }

    @Test
    func testArrayMapIndexedNotNullTypeBoundaries() throws {
        TestStdlibCache.shared.prepare()
        let sources = [
            """
            package accepted
            fun probe(values: Array<out String?>) {
                val result: List<Int> = values.mapIndexedNotNull { index, value ->
                    if (value != null) index else null
                }
                val empty: List<String> = emptyArray<Int>().mapIndexedNotNull { _, _ -> null }
            }
            """,
            """
            package primitive
            fun probe() = intArrayOf(1).mapIndexedNotNull { index, value -> index + value }
            """,
            """
            package wrongreceiver
            fun probe() = 1.mapIndexedNotNull { index, value -> index + value }
            """,
            """
            package nullablebound
            fun probe() = arrayOf(1).mapIndexedNotNull<Int, String?> { _, _ -> null }
            """,
            """
            package wrongresult
            fun probe() {
                val result: List<Int> = arrayOf(1).mapIndexedNotNull { _, _ -> "wrong" }
            }
            """,
            """
            package missingtransform
            fun probe() = arrayOf(1).mapIndexedNotNull()
            """,
            """
            package nullablereceiver
            fun probe(values: Array<Int>?) = values.mapIndexedNotNull { index, value -> index + value }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
            )
            try runSema(ctx)

            let acceptedErrors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            #expect(acceptedErrors.isEmpty, "Expected projected arrays and non-null result inference to resolve: \(acceptedErrors)")

            for path in paths.dropFirst() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected invalid mapIndexedNotNull call to be rejected in \(path)")
            }
        }
    }
}

@Suite
struct ArrayWithIndexTests {
    @Test
    func primitiveIndexedValuesKeepElementTypes() throws {

        let source = ["Byte", "Short", "Int", "Long"].map { type in
            """
            fun check\(type)(xs: \(type)Array) {
                val indexed: Iterable<IndexedValue<\(type)>> = xs.withIndex()
                val iterator: \(type)Iterator = xs.iterator()
                for ((i, x) in indexed) {
                    val index: Int = i
                    val value: \(type) = x
                }
            }
            """
        }.joined(separator: "\n") + "\nfun main() {}"
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["withIndex", "iterator"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 4)
            for call in calls {
                let binding = try #require(sema.bindings.callBinding(for: call))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName ==
                    ["kotlin", "collections", name].map(ctx.interner.intern))
            }
        }
    }

    @Test
    func unsignedPrimitiveArraysResolveIterationExtensions() throws {

        let source = """
            @OptIn(ExperimentalUnsignedTypes::class)
            fun checkUnsignedArrays(
                bytes: UByteArray,
                shorts: UShortArray,
                ints: UIntArray,
                longs: ULongArray
            ) {
                val byteIndexed: Iterable<IndexedValue<UByte>> = bytes.withIndex()
                val shortIndexed: Iterable<IndexedValue<UShort>> = shorts.withIndex()
                val intIndexed: Iterable<IndexedValue<UInt>> = ints.withIndex()
                val longIndexed: Iterable<IndexedValue<ULong>> = longs.withIndex()
                val byteIterator: Iterator<UByte> = bytes.iterator()
                val shortIterator: Iterator<UShort> = shorts.iterator()
                val intIterator: Iterator<UInt> = ints.iterator()
                val longIterator: Iterator<ULong> = longs.iterator()
            }
            fun main() {}
            """
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["withIndex", "iterator"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 4)
            for call in calls {
                let binding = try #require(sema.bindings.callBinding(for: call))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName ==
                    ["kotlin", "collections", name].map(ctx.interner.intern))
            }
        }
    }

    @Test
    func unsignedArrayWithIndexResolvesInBracketDestructuringLoops() throws {
        let source = """
            fun withIndexAndValue(values: UIntArray) {
                for ([i, ui] in values.withIndex()) {
                    val index: Int = i
                    val value: UInt = ui
                }
            }
            fun withValueOnly(values: UIntArray) {
                for ([_, ui] in values.withIndex()) {
                    val value: UInt = ui
                }
            }
            fun withIndexOnly(values: UIntArray) {
                for ([i, _] in values.withIndex()) {
                    val index: Int = i
                }
            }
            fun withSizeOnlyConstructor() {
                for ([i, ui] in UIntArray(2).withIndex()) {
                    val index: Int = i
                    val value: UInt = ui
                }
            }
            fun main() {}
            """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected unsigned withIndex/for-in diagnostics: \(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "withIndex", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName ==
                ["kotlin", "collections", "withIndex"].map(ctx.interner.intern))
        }
    }
}

#if canImport(Testing)
@Suite
struct PrimitiveArrayForEachResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredForEachInOrdinaryScope(useLocal: Bool) throws {
        let declaration = "inline fun IntArray.forEach(action: (Int) -> Unit) { action(this[0]) }"
        let local = useLocal ? declaration : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declaration)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray) { values.forEach(action = { _: Int -> }) }
            fun safe(values: IntArray?) { values?.forEach { _: Int -> } }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("forEach")
        let selected = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)
        }.filter { $0.name == name }
        #expect(selected.count == 2)
        let expected = (useLocal ? ["witness", "forEach"] : ["kotlin", "collections", "forEach"])
            .map(ctx.interner.intern)
        #expect(selected.allSatisfy { $0.fqName == expected })
    }
}

@Suite
struct PrimitiveArrayFilterResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredFiltersInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.filter(predicate: (Int) -> Boolean): Int = 1
        fun IntArray.filterIndexed(predicate: (Int, Int) -> Boolean): Int = 2
        fun IntArray.filterNot(predicate: (Int) -> Boolean): Int = 3
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray): Int = values.filter(predicate = { it > 0 })
            fun indexed(values: IntArray): Int = values.filterIndexed { i, x -> x > i }
            fun safe(values: IntArray?): Int? = values?.filterNot { it > 0 }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["filter", "filterIndexed", "filterNot"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }
}
@Suite
struct PrimitiveArrayAggregationResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredAggregationsInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.reduce(operation: (Int, Int) -> Int): Int = 1
        fun IntArray.reduceIndexed(operation: (Int, Int, Int) -> Int): Int = 2
        fun IntArray.reduceOrNull(operation: (Int, Int) -> Int): Int? = 3
        fun IntArray.fold(initial: Long, operation: (Long, Int) -> Long): Long = initial
        fun IntArray.foldIndexed(initial: Long, operation: (Int, Long, Int) -> Long): Long = initial
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray): Int = values.reduce(operation = { acc, x -> acc - x })
            fun indexed(values: IntArray): Int = values.reduceIndexed { i, acc, x -> acc + i * x }
            fun safe(values: IntArray?): Int? = values?.reduceOrNull { acc, x -> acc + x }
            fun fold(values: IntArray): Long = values.fold(initial = 0L) { acc, _ -> acc }
            fun indexedFold(values: IntArray): Long = values.foldIndexed(0L) { _, acc, _ -> acc }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["reduce", "reduceIndexed", "reduceOrNull", "fold", "foldIndexed"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }
}

@Suite
struct PrimitiveArrayMappingResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredMappingsInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.map(transform: (Int) -> Long): Long = 1L
        fun IntArray.mapIndexed(transform: (Int, Int) -> Long): Long = 2L
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray): Long = values.map(transform = { 4L })
            fun safe(values: IntArray?): Long? = values?.mapIndexed { _, _ -> 5L }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["map", "mapIndexed"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }
}

@Suite
struct PrimitiveArrayNullableMappingResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredNullableMappingsInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun UIntArray.mapNotNull(transform: (UInt) -> String?): String = "unsigned"
        fun IntArray.mapNotNull(transform: (Int) -> String?): String = "existing signed extension"
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: UIntArray): String = values.mapNotNull(transform = { null })
            fun safe(values: IntArray?): String? = values?.mapNotNull { if (it > 0) "x" else null }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        do {
            let member = "mapNotNull"
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == Array(repeating: (prefix + [member]).map(ctx.interner.intern), count: 2))
        }
    }
}

@Suite
struct PrimitiveArrayIteratorResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredIteratorsInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun UIntArray.iterator(): String = "unsigned"
        fun IntArray.iterator(): String = "signed"
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: UIntArray): String = values.iterator()
            fun safe(values: IntArray?): String? = values?.iterator()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        let name = ctx.interner.intern("iterator")
        let selected = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)
        }.filter { $0.name == name }
        #expect(selected.map(\.fqName) == Array(repeating: (prefix + ["iterator"]).map(ctx.interner.intern), count: 2))
    }

    @Test
    func forLoopsStillTypeCheckWithoutStdlib() throws {
        let ctx = try semaContext(from: [
            """
            fun signed(values: IntArray): Int {
                var sum = 0
                for (value in values) sum += value
                return sum
            }
            fun unsigned(values: ULongArray): ULong {
                var sum = 0uL
                for (value in values) sum += value
                return sum
            }
            """,
        ], includeStdlib: false)
        _ = try #require(ctx.sema)
    }
}


@Suite
struct PrimitiveArrayWithIndexResolutionTests {
    @Test(arguments: [false, true])
    func choosesDeclaredWithIndexInOrdinaryScope(useLocal: Bool) throws {
        let declarations = """
        fun UIntArray.withIndex(): String = "unsigned"
        fun IntArray.withIndex(): String = "signed"
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: UIntArray): String = values.withIndex()
            fun safe(values: IntArray?): String? = values?.withIndex()
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        let name = ctx.interner.intern("withIndex")
        let selected = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)
        }.filter { $0.name == name }
        #expect(selected.map(\.fqName) == Array(repeating: (prefix + ["withIndex"]).map(ctx.interner.intern), count: 2))
    }
}

#endif
