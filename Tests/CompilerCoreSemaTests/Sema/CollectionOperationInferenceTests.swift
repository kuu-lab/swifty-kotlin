import Foundation
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionContainsAllReceiverTests {
    @Test
    func iterableAndSequenceReceiversHaveNoContainsAll() throws {
        let ctx = try semaContext(from: """
        fun sequenceParameter(values: Sequence<Int>): Boolean = values.containsAll(listOf(1))
        fun iterableParameter(values: Iterable<Int>): Boolean = values.containsAll(listOf(1))
        fun mutableIterableParameter(values: MutableIterable<Int>): Boolean = values.containsAll(listOf(1))
        fun nullableSequence(values: Sequence<Int>?): Boolean? = values?.containsAll(listOf(1))
        fun nullableIterable(values: Iterable<Int>?): Boolean? = values?.containsAll(listOf(1))
        fun <T : Iterable<Int>> boundedIterable(values: T): Boolean = values.containsAll(listOf(1))
        fun <T : Sequence<Int>> boundedSequence(values: T): Boolean = values.containsAll(listOf(1))
        fun main() {
            val sequence = sequenceOf(1, 2, 3)
            println(sequence.containsAll(listOf(1, 2)))
            println(sequence.containsAll(listOf(9)))
            println(sequence.containsAll(emptyList<Int>()))
            val iterable: Iterable<Int> = sequence.asIterable()
            println(iterable.containsAll(listOf(1, 2)))
            val widened: Iterable<Int> = listOf(1, 2, 3)
            println(widened.containsAll(listOf(1, 2)))
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)

        let diagnostics = ctx.errorDiagnostics
        #expect(diagnostics.count == 12, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
        let sema = try #require(ctx.sema)
        let calls = try containsAllCalls(in: ctx)
        #expect(calls.count == 12)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
    }

    @Test
    func collectionMembersAndExtensionsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun collection(values: Collection<Int>): Boolean = values.containsAll(listOf(1))
        fun list(values: List<Int>): Boolean = values.containsAll(listOf(1))
        fun set(values: Set<Int>): Boolean = values.containsAll(listOf(1))
        fun mutableCollection(values: MutableCollection<Int>): Boolean = values.containsAll(listOf(1))
        fun mutableList(values: MutableList<Int>): Boolean = values.containsAll(listOf(1))
        fun mutableSet(values: MutableSet<Int>): Boolean = values.containsAll(listOf(1))
        fun <T : Collection<Int>> bounded(values: T): Boolean = values.containsAll(listOf(1))
        fun nullable(values: Collection<Int>?): Boolean? = values?.containsAll(listOf(1))
        fun main() {
            println(listOf(1, 2).containsAll(listOf(1)))
            println(setOf(1, 2).containsAll(emptyList<Int>()))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let calls = try containsAllCalls(in: ctx)
        #expect(calls.count == 10)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == sema.types.booleanType)
        }
    }

    @Test
    func bareEmptyListArgumentInfersReceiverElementType() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(listOf(1, 2, 3).containsAll(emptyList()))
            println(setOf("a").containsAll(emptyList()))
            val ints: List<Int> = listOf(1)
            println(ints.containsAll(emptyList()))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let calls = try containsAllCalls(in: ctx)
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test
    func userDefinedIterableAndSequenceExtensionsAndMembersStillResolve() throws {
        let ctx = try semaContext(from: """
        fun Iterable<Int>.containsAll(elements: Collection<Int>): Boolean = true
        fun Sequence<Int>.containsAll(elements: Collection<Int>): Boolean = false
        class Items : Iterable<Int> {
            override fun iterator(): Iterator<Int> = listOf(1).iterator()
            fun containsAll(elements: Collection<Int>): Boolean = true
        }
        fun iterable(values: Iterable<Int>): Boolean = values.containsAll(listOf(1))
        fun sequence(values: Sequence<Int>): Boolean = values.containsAll(listOf(1))
        fun member(values: Items): Boolean = values.containsAll(listOf(1))
        fun main() {
            println(sequenceOf(1).containsAll(listOf(1)))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let calls = try containsAllCalls(in: ctx)
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let fileID = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            #expect(ctx.sourceManager.origin(of: fileID) == .user)
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
        }
    }

    private func containsAllCalls(in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                name = callee
            default:
                return nil
            }
            guard name == KnownCompilerNames(interner: ctx.interner).containsAll,
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                return nil
            }
            return id
        }
    }
}

@Suite
struct CollectionCountPredicateResolutionTests {
    @Test(arguments: [
        "values.count { it + 1 }",
        "values.count(1)",
        "values.count({ true }, { false })",
    ])
    func invalidCountPredicateIsRejected(expression: String) throws {
        let source = """
        fun main() {
            val values: Collection<Int> = listOf(0, 1, 2)
            println(\(expression))
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(!errors.isEmpty)
        #expect(errors.contains {
            $0.code.hasPrefix("KSWIFTK-SEMA-") || $0.code.hasPrefix("KSWIFTK-TYPE-")
        })
    }
}

@Suite
struct CollectionHOFExpectedTypeBackpropTests {
    @Test(arguments: [false, true])
    func flatMapTransformInfersNestedGenericFromExpectedResult(useLibrary: Bool) throws {
        if useLibrary { TestStdlibCache.shared.prepare() }
        let source = """
        class TQ(val v: String)
        class Ctx(val sa: TQ?)

        class Reg {
            fun <T> resolve(q: TQ, c: Ctx): T? = null
            fun <T> f(c: Ctx): T? = c.sa?.let { resolve(it, c) }
        }

        class Sc {
            fun <T> getAll(c: String): List<T> = listOf()
            fun <T> getAllIndexed(i: Int, c: String): List<T> = listOf()
            fun <T> all(l: List<String>): List<T> =
                listOf<T>() + l.flatMap { k -> getAll(k) }
            fun <T> direct(l: List<String>): List<T> =
                l.flatMap { k -> getAll(k) }
            fun <T> mid(l: List<String>): List<T> {
                val m: List<T> = l.flatMap { k -> getAll(k) }
                return m
            }
            fun <T> indexed(l: List<String>): List<T> =
                l.flatMapIndexed { i, k -> getAllIndexed(i, k) }
            fun <T> iterable(it: Iterable<String>): List<T> =
                it.flatMap { k -> getAll(k) }
            fun <T> seq(s: Sequence<String>): Sequence<T> =
                s.flatMap { k -> getAll(k) }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = useLibrary ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "Expected flatMap transform type arguments to back-propagate from the enclosing expected type, got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test(arguments: [false, true])
    func firstNotNullTransformInfersNestedGenericFromExpectedResult(useLibrary: Bool) throws {
        if useLibrary { TestStdlibCache.shared.prepare() }
        let source = """
        class Scope(val id: String = "") {
            val linkedScopes = ArrayList<Scope>()
        }

        fun <T> resolveFromContextOrNull(scope: Scope, lookupParent: Boolean = true): T? = null
        fun <T> resolveFromContext(scope: Scope, lookupParent: Boolean = true): T = TODO()
        fun flatten(scopes: List<Scope>): Set<Scope> = scopes.toSet()

        fun <T> findOrNull(scope: Scope): T? {
            val hasSingleLink = scope.linkedScopes.size == 1
            val parentScopes = if (!hasSingleLink && scope.linkedScopes.size > 1) flatten(scope.linkedScopes) else scope.linkedScopes
            return parentScopes.firstNotNullOfOrNull {
                resolveFromContextOrNull(it, lookupParent = hasSingleLink)
            }
        }

        fun <T> findNonNull(scope: Scope): T {
            val parentScopes = scope.linkedScopes
            return parentScopes.firstNotNullOf {
                resolveFromContext(it, lookupParent = true)
            }
        }

        fun findConcrete(scope: Scope): String? {
            return scope.linkedScopes.firstNotNullOfOrNull {
                resolveFromContextOrNull(it, lookupParent = true)
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = useLibrary ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "Expected firstNotNullOf/OrNull transform type arguments to back-propagate from the enclosing expected type, got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func firstNotNullTransformKeepsNullableSeedForUnitExpectedResult() throws {
        let source = """
        fun makeUnit(): Unit {}

        fun unitResult(values: List<Int>): Unit {
            val selected: Unit = values.firstNotNullOf {
                if (it == 2) makeUnit() else null
            }
        }

        fun nullableUnitResult(values: List<Int>): Unit? {
            val selected: Unit? = values.firstNotNullOfOrNull {
                if (it == 2) makeUnit() else null
            }
            return selected
        }

        fun explicitStringResult(values: List<Int>): String? =
            values.firstNotNullOfOrNull {
                if (it == 2) null else "found"
            }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: nil)
            try runSema(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "Expected nullable firstNotNull transform seeds for Unit and explicit result types, got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test(arguments: [false, true])
    func unconstrainedFlatMapTransformStillRejects(useLibrary: Bool) throws {
        if useLibrary { TestStdlibCache.shared.prepare() }
        let source = """
        class Sc {
            fun <T> getAll(c: String): List<T> = listOf()
            fun bad(l: List<String>) {
                val x = l.flatMap { k -> getAll(k) }
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library = useLibrary ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(ctx)
            #expect(
                ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" },
                "Expected the unconstrained nested generic call to keep failing, got: \(ctx.diagnostics.diagnostics)"
            )
        }
    }
}

@Suite
struct CollectionHOFManifestDecodeErrorTests {

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            """
            package sample0

                    fun test(values: List<String>) {
                        values.mapIndexed { i, s -> s }
                        values.groupBy { it.length }
                        values.partition { it.length > 3 }
                    }

            """,
            """
            package sample1

                    fun test(values: List<Int>) {
                        values.windowed(3, 2, true) { window ->
                            window.size
                        }
                    }

            """,
            """
            package sample2
            fun noop() {}
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            _ = try #require(ctx.ast)

            let sema = try #require(ctx.sema)

            let interner = ctx.interner

            do {

                let sample0Path = paths[0]

                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                let collectionsFQ: [InternedString] = [
                    interner.intern("kotlin"),
                    interner.intern("collections"),
                ]

                let mapIndexedSource = sema.symbols.lookup(
                    fqName: collectionsFQ + [interner.intern("mapIndexed")]
                )
                #expect(mapIndexedSource != nil, "mapIndexed bundled source must exist without external metadata")
                if let mapIndexedSource {
                    let symbol = try #require(sema.symbols.symbol(mapIndexedSource))
                    #expect(!symbol.flags.contains(.synthetic), "mapIndexed must be a real bundled source declaration")
                }

                let partitionSymbolID = sema.symbols.lookup(
                    fqName: collectionsFQ + [interner.intern("partition")]
                )
                #expect(partitionSymbolID != nil, "Bundled source for 'partition' must exist without external metadata")
                if let partitionSymbolID {
                    let partitionSymbol = try #require(sema.symbols.symbol(partitionSymbolID))
                    #expect(!partitionSymbol.flags.contains(.synthetic), "partition must be a real bundled source declaration")
                    #expect(sema.symbols.externalLinkName(for: partitionSymbolID) == nil)
                }

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sample0Diagnostics)

            }

            do {

                let sample1Path = paths[1]

                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                let collectionsFQ: [InternedString] = [
                    interner.intern("kotlin"),
                    interner.intern("collections"),
                ]
                let windowedCandidates = sema.symbols.lookupAll(
                    fqName: collectionsFQ + [interner.intern("windowed")]
                )
                let windowedTransform = windowedCandidates.first { symID in
                    guard let sig = sema.symbols.functionSignature(for: symID) else {
                        return false
                    }
                    return sig.parameterTypes.count == 4
                }

                #expect(windowedTransform != nil, "Bundled source for Iterable.windowed(size, step, partialWindows, transform) must exist")
                if let windowedTransform {
                    #expect(sema.symbols.externalLinkName(for: windowedTransform) == nil)
                    let fileID = try #require(sema.symbols.sourceFileID(for: windowedTransform))
                    #expect(ctx.sourceManager.path(of: fileID) == "__bundled_kotlin/collections/ListWindowChunk.kt")
                }

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sample1Diagnostics)

            }

            do {

                let collectionsFQ: [InternedString] = [
                    interner.intern("kotlin"),
                    interner.intern("collections"),
                ]

                let hofMembers = [
                    "mapIndexed", "flatMap", "associate",
                    "associateBy", "associateWith",
                    "groupBy", "partition",
                ]

                for memberName in hofMembers {
                    let symbolIDs = sema.symbols.lookupAll(
                        fqName: collectionsFQ + [interner.intern(memberName)]
                    )
                    #expect(!symbolIDs.isEmpty, "Expected bundled source declaration for '\(memberName)'")
                    for symbolID in symbolIDs {
                        let flags = try #require(sema.symbols.symbol(symbolID)?.flags)
                        #expect(!flags.contains(.synthetic), "Expected '\(memberName)' to be backed by bundled Kotlin source")
                        #expect(sema.symbols.externalLinkName(for: symbolID) == nil)
                    }
                }

            }

        }
    }

}

@Suite(.serialized)
struct CollectionPrimitiveArrayConversionTests {
    @Test
    func listAndArrayLiteralsResolvePrimitiveConversions() throws {
        let source = """
        fun main() {
            val listBooleans = listOf(true, false).toBooleanArray()
            val listBytes = listOf(1.toByte(), 2.toByte()).toByteArray()
            val listChars = listOf('a', 'b').toCharArray()
            val listDoubles = listOf(1.5, 2.5).toDoubleArray()
            val listFloats = listOf(1.0f, 2.0f).toFloatArray()
            val listInts = listOf(1, 2).toIntArray()
            val listLongs = listOf(1L, 2L).toLongArray()
            val listShorts = listOf(1.toShort(), 2.toShort()).toShortArray()

            val arrayBooleans = arrayOf(true, false).toBooleanArray()
            val arrayBytes = arrayOf(1.toByte(), 2.toByte()).toByteArray()
            val arrayChars = arrayOf('a', 'b').toCharArray()
            val arrayDoubles = arrayOf(1.5, 2.5).toDoubleArray()
            val arrayFloats = arrayOf(1.0f, 2.0f).toFloatArray()
            val arrayInts = arrayOf(1, 2).toIntArray()
            val arrayLongs = arrayOf(1L, 2L).toLongArray()
            val arrayShorts = arrayOf(1.toShort(), 2.toShort()).toShortArray()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct CollectionMinusElementResolutionTests {
    @Test
    func declaredOwnersPreserveCollectionResultShapes() throws {
        let ctx = try semaContext(from: """
        fun iterable(xs: Iterable<Int>): List<Int> = xs.minusElement(element = 1)
        fun list(xs: List<Int>): List<Int> = xs.minusElement(1)
        fun set(xs: Set<Int>): Set<Int> = xs.minusElement(1)
        fun sequence(xs: Sequence<Int>): Sequence<Int> = xs.minusElement(1)
        fun array(xs: Array<Int>): List<Int> = xs.minusElement(1)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: "minusElement", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
        )
        #expect(calls.count == 5)
        var owners: [String: Int] = [:]
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(info) = sema.types.kind(of: receiver) else {
                Issue.record("Expected nominal declared minusElement receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(info.classSymbol))
            owners[owner.fqName.map(ctx.interner.resolve).joined(separator: "."), default: 0] += 1
        }
        #expect(owners == [
            "kotlin.collections.Iterable": 2,
            "kotlin.collections.Set": 1,
            "kotlin.sequences.Sequence": 1,
            "kotlin.Array": 1,
        ])
    }

    @Test
    func noStdlibDoesNotInventMinusElement() throws {
        let ctx = try semaContext(from: """
        fun list(xs: List<Int>) = xs.minusElement(1)
        fun sequence(xs: Sequence<Int>) = xs.minusElement(1)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 2)
    }

    @Test
    func localListExtensionWins() throws {
        let ctx = try semaContext(from: """
        fun <T> List<T>.minusElement(element: T): String = "local"
        fun test(xs: List<Int>): String = xs.minusElement(1)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: "minusElement", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
        )
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let file = try #require(sema.symbols.sourceFileID(for: callee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }
}
