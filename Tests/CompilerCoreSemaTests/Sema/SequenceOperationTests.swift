@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SequenceQuantifierSourceTests {
    @Test func aliasesBindAllFiveSequenceOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlin.sequences.any as seqAny
        import kotlin.sequences.all as seqAll
        import kotlin.sequences.none as seqNone
        import kotlin.sequences.constrainOnce as seqConstrainOnce

        fun <T> check(values: Sequence<T>, predicate: (T) -> Boolean) {
            val nonempty: Boolean = values.seqAny()
            val present: Boolean = values.seqAny(predicate = predicate)
            val allMatch: Boolean = values.seqAll(predicate = predicate)
            val empty: Boolean = values.seqNone()
            val noMatches: Boolean = values.seqNone(predicate = predicate)
            val constrained: Sequence<T> = values.seqConstrainOnce()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        var arities: [String: Set<Int>] = [:]
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile,
                  ["seqAny", "seqAll", "seqNone", "seqConstrainOnce"].contains(ctx.interner.resolve(name))
            else { continue }
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(symbol.visibility == .public)
            #expect(Array(symbol.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "sequences"])
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            let expectedLink = ctx.interner.resolve(name) == "seqConstrainOnce" ? "kk_sequence_constrainOnce" : nil
            #expect(sema.symbols.externalLinkName(for: callee) == expectedLink)
            arities[ctx.interner.resolve(symbol.name), default: []].insert(signature.parameterTypes.count)
        }
        #expect(arities == ["any": [0, 1], "all": [1], "none": [0, 1], "constrainOnce": [0]])
    }
}

@Suite
struct SequenceAssociationSourceMigrationTests {
    @Test
    func groupByToKeepsOfficialAndCompatibilityImports() throws {
        let source = """
        import kotlin.sequences.groupByTo as officialGroup
        import kotlin.collections.groupByTo as legacyGroup

        fun use(values: Sequence<String>) {
            values.officialGroup(destination = mutableMapOf<Int, MutableList<String>>(), keySelector = { it.length })
            values.officialGroup(mutableMapOf<Int, MutableList<String>>(), { it.length }, { it })
            values.legacyGroup(destination = mutableMapOf<Int, MutableList<String>>(), keySelector = { it.length })
            values.legacyGroup(mutableMapOf<Int, MutableList<String>>(), { it.length }, { it })
            values.groupByTo(mutableMapOf<Int, MutableList<String>>()) { it.length }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        var verified = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile
            else { continue }
            let callName = ctx.interner.resolve(name)
            guard ["officialGroup", "legacyGroup", "groupByTo"].contains(callName) else { continue }
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            let owner = callName == "legacyGroup" ? "collections" : "sequences"
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", owner, "groupByTo"])
            #expect(symbol.visibility == .public)
            #expect(symbol.flags.contains(.inlineFunction))
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            verified += 1
        }
        #expect(verified == 5)
    }

    @Test
    func canonicalAliasesBindAllEightSourceOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlin.sequences.associate as seqAssociate
        import kotlin.sequences.associateBy as seqAssociateBy
        import kotlin.sequences.associateByTo as seqAssociateByTo
        import kotlin.sequences.associateTo as seqAssociateTo
        import kotlin.sequences.associateWith as seqAssociateWith
        import kotlin.sequences.associateWithTo as seqAssociateWithTo

        fun <T> use(values: Sequence<T>, destination: MutableMap<Any?, Any?>) {
            val pairs: Map<T, T> = values.seqAssociate(transform = { it to it })
            val by: Map<T, T> = values.seqAssociateBy(keySelector = { it })
            val transformed: Map<T, T> = values.seqAssociateBy(keySelector = { it }, valueTransform = { it })
            val byTo: MutableMap<Any?, Any?> = values.seqAssociateByTo(destination, keySelector = { it })
            val transformedTo: MutableMap<Any?, Any?> = values.seqAssociateByTo(destination, { it }, { it })
            val to: MutableMap<Any?, Any?> = values.seqAssociateTo(destination, transform = { it to it })
            val with: Map<T, T> = values.seqAssociateWith(valueSelector = { it })
            val withTo: MutableMap<Any?, Any?> = values.seqAssociateWithTo(destination, valueSelector = { it })
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        let calls: [ExprID] = ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile,
                  ctx.interner.resolve(name).hasPrefix("seqAssociate")
            else { return nil }
            return id
        }
        #expect(calls.count == 8)
        var chosenSymbols = Set<SymbolID>()
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            chosenSymbols.insert(chosen)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(Array(symbol.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "sequences"])
            #expect(symbol.visibility == .public)
            #expect(symbol.flags.contains(.inlineFunction))
            #expect(!symbol.flags.contains(.synthetic))
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(sema.symbols.externalLinkName(for: chosen) == nil)
            let file = try #require(sema.symbols.sourceFileID(for: chosen))
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceAssociations.kt")
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected Sequence receiver")
                continue
            }
            #expect(sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            if ctx.interner.resolve(symbol.name).hasPrefix("associateWith") {
                let names = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                #expect(names.last == "valueSelector")
            }
        }
        #expect(chosenSymbols.count == 8)

        let collections = ["kotlin", "collections"].map(ctx.interner.intern)
        for name in ["associate", "associateBy", "associateByTo", "associateTo", "associateWith", "associateWithTo"] {
            let oldSequenceOverloads = sema.symbols.lookupAll(fqName: collections + [ctx.interner.intern(name)]).filter {
                guard let receiver = sema.symbols.functionSignature(for: $0)?.receiverType,
                      case let .classType(receiverClass) = sema.types.kind(of: receiver)
                else { return false }
                return sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"]
            }
            #expect(oldSequenceOverloads.isEmpty, "No stale kotlin.collections Sequence.\(name) overloads")
        }
    }
}

@Suite
struct SequenceExtensionReceiverInferenceTests {
    @Test(arguments: ["mapIndexedNotNull", "filterIndexed"], [false, true])
    func indexedSequenceTransformRequiresAnActualDeclaration(_ member: String, literal: Bool) throws {
        let result = member == "filterIndexed" ? "Boolean" : "Int?"
        let argument = literal ? "{ index, element -> callback(index, element) }" : "callback"
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, callback: (Int, Int) -> \(result)) {
                values.\(member)(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
    }

    @Test
    func localIndexedSequenceTransformsResolveNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.mapIndexedNotNull(transform: (Int, Int) -> Int?): Int =
            transform(0, 1) ?: 2
        fun Sequence<Int>.filterIndexed(predicate: (Int, Int) -> Boolean): Int =
            if (predicate(0, 1)) 3 else 4

        fun mapped(values: Sequence<Int>): Int = values.mapIndexedNotNull { index, item -> index + item }
        fun filtered(values: Sequence<Int>): Int = values.filterIndexed { index, item -> index == item }
        """, includeStdlib: false)
    }

    @Test(arguments: ["predicate", "{ element -> predicate(element) }"])
    func sequenceFilterNotRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, predicate: (Int) -> Boolean) {
                values.filterNot(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "filterNot")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceFilterNotStillResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.filterNot(predicate: (Int) -> Boolean): Int =
            if (predicate(7)) 1 else 2

        fun probe(values: Sequence<Int>, predicate: (Int) -> Boolean): Int =
            values.filterNot(predicate)
        """, includeStdlib: false)
    }

    @Test(arguments: ["action", "{ element -> action(element) }"])
    func sequenceOnEachRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, action: (Int) -> Unit) {
                values.onEach(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "onEach")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceOnEachStillResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.onEach(action: (Int) -> Unit): Int {
            action(7)
            return 8
        }

        fun probe(values: Sequence<Int>, action: (Int) -> Unit): Int =
            values.onEach(action)
        """, includeStdlib: false)
    }

    @Test(arguments: ["action", "{ index, element -> action(index, element) }"])
    func sequenceOnEachIndexedRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, action: (Int, Int) -> Unit) {
                values.onEachIndexed(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "onEachIndexed")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceOnEachIndexedStillResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.onEachIndexed(action: (Int, Int) -> Unit): Int {
            action(0, 7)
            return 8
        }

        fun probe(values: Sequence<Int>, action: (Int, Int) -> Unit): Int =
            values.onEachIndexed(action)
        """, includeStdlib: false)
    }

    private let declarations = """
    import kotlin.sequences.SequenceScope
    class Path(val n: Int)
    suspend fun SequenceScope<Int>.yieldI(x: Int) { yield(x) }
    suspend fun SequenceScope<Path>.collect(path: Path) { yield(path) }
    suspend fun SequenceScope<Int>.collect(value: Int) { yield(value) }
    suspend fun <T> SequenceScope<T>.yieldValue(value: T) { yield(value) }
    fun accept(path: Path) {}
    """

    @Test(arguments: ["transform", "{ item -> transform(item) }"])
    func sequenceMapNotNullRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, transform: (Int) -> Int?) {
                values.mapNotNull(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "mapNotNull")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceMapNotNullResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.mapNotNull(transform: (Int) -> Int?): Int =
            transform(0) ?: 1

        fun probe(values: Sequence<Int>, transform: (Int) -> Int?): Int =
            values.mapNotNull(transform)
        """, includeStdlib: false)
    }

    @Test(arguments: ["flatMap", "flatMapIndexed"], [false, true])
    func sequenceFlatMapRequiresAnActualDeclaration(_ member: String, literal: Bool) throws {
        let parameters = member == "flatMap" ? "Int" : "Int, Int"
        let lambda = member == "flatMap" ? "{ item -> transform(item) }" : "{ index, item -> transform(index, item) }"
        let argument = literal ? lambda : "transform"
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, transform: (\(parameters)) -> Sequence<Int>) {
                values.\(member)(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceFlatMapResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.flatMap(transform: (Int) -> Int): Int = transform(7)
        fun Sequence<Int>.flatMapIndexed(transform: (Int, Int) -> Int): Int = transform(0, 7)

        fun flat(values: Sequence<Int>): Int = values.flatMap { it }
        fun indexed(values: Sequence<Int>): Int = values.flatMapIndexed { i, value -> i + value }
        """, includeStdlib: false)
    }

    @Test
    func infersElementFromExtensionReceiver() throws {
        let statements = [
            "val s = sequence { yieldI(2) }; val n: Int = s.first() + 1",
            "val s = sequence { collect(Path(1)) }; val n: Int = s.first().n; accept(s.first())",
            "val s = iterator { collect(Path(1)) }; accept(s.next())",
            "val s = sequence { this.collect(Path(1)) }; accept(s.first())",
            "val s = sequence { yield(Path(1)); collect(Path(2)) }; accept(s.first())",
            "val s = sequence<Path> { collect(Path(1)) }; accept(s.first())",
            "val s: Sequence<Path> = sequence { collect(Path(1)) }; accept(s.first())",
            "val s = sequence { yieldValue(Path(1)) }; accept(s.first())",
            "val s = sequence { val nested = sequence { yieldI(2) }; collect(Path(1)) }; accept(s.first())",
            "val s = sequence { if (true) collect(Path(1)) else collect(Path(2)) }; accept(s.first())",
            "val s = sequence { listOf(1).forEach { collect(Path(it)) } }; accept(s.first())",
            "val s = sequence { with(0) { collect(Path(1)) } }; accept(s.first())",
        ]
        let functions = statements.enumerated().map { index, statement in
            "fun case\(index)() { \(statement) }"
        }.joined(separator: "\n")
        _ = try semaContext(
            from: declarations + "\n" + functions,
            includeStdlib: true
        )
    }

    @Test(arguments: ["transform", "{ item -> transform(item) }"])
    func sequenceMapRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, transform: (Int) -> Int) {
                values.map(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "map")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceMapResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.map(transform: (Int) -> Int): Int = transform(0)

        fun probe(values: Sequence<Int>, transform: (Int) -> Int): Int =
            values.map(transform)
        """, includeStdlib: false)
    }

    @Test
    func memberExtensionUsesBuilderExtensionReceiver() throws {
        _ = try semaContext(from: declarations + """

        class Owner {
            suspend fun SequenceScope<Path>.owned() { yield(Path(1)) }
            fun build() {
                val s = sequence { owned() }
                accept(s.first())
            }
        }
        """, includeStdlib: true)
    }

    @Test(arguments: ["transform", "{ index, item -> transform(index, item) }"])
    func sequenceMapIndexedRequiresAnActualDeclaration(_ argument: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, transform: (Int, Int) -> Int) {
                values.mapIndexed(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "mapIndexed")],
            includeStdlib: false
        )
    }

    @Test
    func localSequenceMapIndexedResolvesNormallyWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.mapIndexed(transform: (Int, Int) -> Int): Int =
            transform(0, 1)

        fun probe(values: Sequence<Int>, transform: (Int, Int) -> Int): Int =
            values.mapIndexed(transform)
        """, includeStdlib: false)
    }

    @Test
    func explicitOtherReceiverDoesNotConstrainBuilder() throws {
        _ = try semaContext(from: declarations + """

        suspend fun SequenceScope<Path>.outer(other: SequenceScope<Int>) {
            val s = sequence {
                other.yieldI(2)
                collect(Path(1))
            }
            accept(s.first())
        }
        """, includeStdlib: true)
    }

    @Test(arguments: ["filter", "none"], [false, true])
    func sequencePredicateRequiresAnActualDeclaration(_ member: String, literal: Bool) throws {
        let argument = literal ? "{ item -> predicate(item) }" : "predicate"
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, predicate: (Int) -> Boolean) {
                values.\(member)(\(argument))
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
    }

    @Test
    func sequencePredicateCleanupKeepsZeroArgumentAndLocalCalls() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.none(predicate: (Int) -> Boolean): Int = if (predicate(7)) 1 else 0
        fun Sequence<Int>.filter(predicate: (Int) -> Boolean): Int = if (predicate(7)) 1 else 0

        fun probe(values: Sequence<Int>, predicate: (Int) -> Boolean) {
            val hasNoValues: Boolean = values.none()
            val size: Int = values.count()
            val localNone: Int = values.none(predicate)
            val localFilter: Int = values.filter(predicate)
        }
        """, includeStdlib: false)
    }

    @Test(arguments: [
        "values.plusElement()", "values.constrainOnce(1)", "values.elementAt()",
        "values.elementAtOrNull(0, 1)", "values.max(1)", "values.filterNotNull(1)",
    ])
    func sequencePredicateCleanupRejectsUnregisteredFallbackArities(_ call: String) throws {
        _ = try semaContext(
            from: "fun probe(values: Sequence<Int>) { \(call) }",
            expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member function")],
            includeStdlib: false
        )
    }

    @Test
    func sequencePredicateCleanupPreservesUserOverloadsAtOtherArities() throws {
        _ = try semaContext(from: """
        fun Sequence<Int>.plusElement(value: Int, increment: Int): Int = value + increment
        fun Sequence<Int>.elementAtOrNull(value: Int, replacement: Int): Int = replacement
        fun Sequence<Int>.filterNotNull(value: String): String = value

        fun probe(values: Sequence<Int>) {
            val plus: Int = values.plusElement(1, 2)
            val element: Int = values.elementAtOrNull(1, 2)
            val filter: String = values.filterNotNull("local")
        }
        """, includeStdlib: false)
    }

    @Test
    func flatMapLambdaResultsSelectBothDeclaredOverloadsThroughAliases() throws {
        let context = try semaContext(from: """
        import kotlin.sequences.flatMap
        import kotlin.sequences.flatMap as expanded
        import kotlin.sequences.flatMapIndexed
        import kotlin.sequences.flatMapIndexed as expandedIndexed

        fun <T> probe(values: Sequence<T>, sequence: Sequence<T>, iterable: Iterable<T>) {
            val a: Sequence<T> = values.flatMap(transform = { sequence })
            val b: Sequence<T> = values.flatMap(transform = { iterable })
            val c: Sequence<T> = values.expanded { sequence }
            val d: Sequence<T> = values.expanded { iterable }
            val e: Sequence<T> = values.flatMapIndexed(transform = { _, _ -> sequence })
            val f: Sequence<T> = values.flatMapIndexed(transform = { _, _ -> iterable })
            val g: Sequence<T> = values.expandedIndexed { _, _ -> sequence }
            val h: Sequence<T> = values.expandedIndexed { _, _ -> iterable }
        }
        """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let userFile = try #require(context.sourceManager.fileIDs().first {
            context.sourceManager.origin(of: $0) == .user
        })
        var bindings: [String: [SymbolID]] = [:]
        for rawID in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(rawID))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile
            else { continue }
            let text = context.interner.resolve(name)
            guard ["flatMap", "expanded", "flatMapIndexed", "expandedIndexed"].contains(text) else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(Array(symbol.fqName.dropLast()).map(context.interner.resolve) == ["kotlin", "sequences"])
            bindings[text, default: []].append(chosen)
        }
        for (regular, alias) in [("flatMap", "expanded"), ("flatMapIndexed", "expandedIndexed")] {
            let regularSymbols = Set(bindings[regular, default: []])
            let aliasSymbols = Set(bindings[alias, default: []])
            #expect(regularSymbols.count == 2)
            #expect(aliasSymbols == regularSymbols)
        }
    }
}

@Suite
struct SequenceFactoryLifecycleTests {
    // KUU-1073: a nullable callback result must infer T = Int, not Int?.
    @Test(arguments: [
        "generateSequence { if (true) 1 else null }",
        "generateSequence { 1 as Int? }",
        "generateSequence { i = i + 1; if (i <= 3) i else null }",
        "generateSequence { 1 }",
    ])
    func nullableGeneratorLambdaInfersNonNullableElement(expression: String) throws {
        let source = """
        fun probe() {
            var i = 0
            val values = \(expression)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let generateSequence = ctx.interner.intern("generateSequence")
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == generateSequence
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.intType])
        let resultType = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(sequence) = sema.types.kind(of: resultType) else {
            Issue.record("Expected Sequence<Int>, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(sequence.args == [.invariant(sema.types.intType)])
    }

    @Test(arguments: [
        "val values: Sequence<String> = generateSequence { if (true) 1 else null }",
        "val values = generateSequence<Int?> { 1 as Int? }",
    ])
    func nullableGeneratorStillRejectsIncompatibleTypes(statement: String) throws {
        let ctx = try semaContext(from: "fun probe() { \(statement) }", expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected rejection of \(statement)")
    }

    @Test(arguments: [
        "Sequence(iterator = { listOf(1).iterator() })",
        "Sequence({ listOf(1).iterator() })",
        "Sequence { listOf(1).iterator() }",
    ])
    func factoryUsesCanonicalSourceAndIteratorParameter(expression: String) throws {
        let ctx = try semaContext(from: "fun probe(): Sequence<Int> = \(expression)", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == names.sequence
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = binding.chosenCallee
        let symbol = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceFactories.kt")
        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.flags.contains(.inlineFunction))
        #expect(sema.symbols.externalLinkName(for: chosen) == nil)
        #expect(signature.valueParameterAllowsNonLocalReturn == [false])
        #expect(signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0)?.name
        } == [names.iterator])
        let declarations = sema.symbols.lookupAll(fqName: names.kotlinSequenceFQName)
        #expect(declarations.filter { sema.symbols.symbol($0)?.kind == .function } == [chosen])
    }

    @Test(arguments: [
        ("generateSequence<Int>(nextFunction = { null })", ["nextFunction"]),
        ("generateSequence(seed = 1, nextFunction = { null })", ["seed", "nextFunction"]),
        ("generateSequence<Int>(seedFunction = { 1 }, nextFunction = { null })", ["seedFunction", "nextFunction"]),
        ("generateSequence<Int>(seedFunction = { throw IllegalStateException(\"retry\") }, nextFunction = { null })", ["seedFunction", "nextFunction"]),
    ])
    func generatorOverloadsKeepCanonicalSourceAndParameterNames(expression: String, parameters: [String]) throws {
        let ctx = try semaContext(from: "fun probe(): Sequence<Int> = \(expression)", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let generateSequence = ctx.interner.intern("generateSequence")
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == generateSequence
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = binding.chosenCallee
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceFactories.kt")
        #expect(signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0)?.name
        } == parameters.map(ctx.interner.intern))
    }

    @Test
    func genericGeneratorUsesCanonicalSource() throws {
        let source = """
        fun <T : Any> probe(seed: () -> T?, next: (T) -> T?): Sequence<T> =
            generateSequence(seedFunction = seed, nextFunction = next)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let generateSequence = ctx.interner.intern("generateSequence")
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == generateSequence
        })
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceFactories.kt")
        #expect(sema.symbols.externalLinkName(for: chosen) == nil)
        #expect(sema.symbols.symbol(chosen)?.flags.contains(.synthetic) == false)
    }

    @Test(arguments: [
        ("Iterator<String?>", "iterator"),
        ("Iterable<String?>", "elements"),
        ("Sequence<String?>", "sequence"),
    ])
    func nullableYieldAllUsesCanonicalScopeAndParameterNames(argument: String, parameter: String) throws {
        let source = "suspend fun SequenceScope<String?>.probe(values: \(argument)) { this.yieldAll(\(parameter) = values) }"
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return name == names.yieldAll
        })
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let info = try #require(sema.symbols.symbol(chosen))
        #expect(info.fqName == names.kotlinSequencesPackage + [names.sequenceScope, names.yieldAll])
        #expect(!info.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceScope/SequenceScope.kt")
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name } == [ctx.interner.intern(parameter)])
    }
}

@Suite
struct SequenceFirstSourceMigrationTests {
    @Test
    func canonicalAliasesBindAllSixSourceOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlin.sequences.first as seqFirst
        import kotlin.sequences.firstOrNull as seqFirstOrNull
        import kotlin.sequences.firstNotNullOf as seqFirstNotNullOf
        import kotlin.sequences.firstNotNullOfOrNull as seqFirstNotNullOfOrNull
        fun <T> use(values: Sequence<T>) {
            val first: T = values.seqFirst()
            val match: T = values.seqFirst(predicate = { true })
            val nullable: T? = values.seqFirstOrNull()
            val nullableMatch: T? = values.seqFirstOrNull(predicate = { true })
            val transformed: String = values.seqFirstNotNullOf(transform = { if (it == null) null else "hit" })
            val transformedOrNull: String? = values.seqFirstNotNullOfOrNull(transform = { if (it == null) null else "hit" })
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        let calls: [ExprID] = ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile,
                  ctx.interner.resolve(name).hasPrefix("seqFirst")
            else { return nil }
            return id
        }
        #expect(calls.count == 6)
        var chosenSymbols = Set<SymbolID>()
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            chosenSymbols.insert(chosen)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(Array(symbol.fqName.dropLast()).map(ctx.interner.resolve) == ["kotlin", "sequences"])
            #expect(symbol.visibility == .public)
            #expect(!symbol.flags.contains(.synthetic))
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(sema.symbols.externalLinkName(for: chosen) == nil)
            let file = try #require(sema.symbols.sourceFileID(for: chosen))
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/sequences/SequenceConversionsAndSetOps.kt")
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(symbol.flags.contains(.inlineFunction) == !signature.valueParameterSymbols.isEmpty)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected Sequence receiver")
                continue
            }
            #expect(sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            let symbolName = ctx.interner.resolve(symbol.name)
            let names = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
            switch symbolName {
            case "first", "firstOrNull":
                if !names.isEmpty {
                    #expect(names == ["predicate"])
                    #expect(signature.valueParameterAllowsNonLocalReturn == [true])
                }
            case "firstNotNullOf", "firstNotNullOfOrNull":
                #expect(names == ["transform"])
                #expect(signature.valueParameterAllowsNonLocalReturn == [true])
                #expect(signature.typeParameterSymbols.count == 2)
                #expect(signature.typeParameterUpperBoundsList[1] == [sema.types.anyType])
                let transform = try #require(signature.parameterTypes.first)
                guard case let .functionType(transformType) = sema.types.kind(of: transform),
                      case let .typeParam(resultType) = sema.types.kind(of: transformType.returnType)
                else {
                    Issue.record("Expected nullable transform result type parameter")
                    continue
                }
                #expect(resultType.symbol == signature.typeParameterSymbols[1])
                #expect(resultType.nullability == .nullable)
            default:
                Issue.record("Unexpected symbol name: \(symbolName)")
            }
        }
        #expect(chosenSymbols.count == 6)

        for name in ["first", "firstOrNull"] {
            let oldSequenceOverloads = sema.symbols.lookupAll(fqName: ["kotlin", "collections", name].map(ctx.interner.intern)).filter {
                guard let receiver = sema.symbols.functionSignature(for: $0)?.receiverType,
                      case let .classType(receiverClass) = sema.types.kind(of: receiver)
                else { return false }
                return sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"]
            }
            #expect(oldSequenceOverloads.isEmpty, "No stale kotlin.collections Sequence.\(name) overload")
        }
    }
}

/// KSP-1351: the whole last family (`last`, `last(predicate)`,
/// `lastOrNull`, `lastOrNull(predicate)`) resolves via the canonical
/// `kotlin.sequences` source declarations — lazy iterator implementations
/// living in SequenceConversionsAndSetOps.kt — not via a synthetic stub or
/// an `@KsSymbolName` external link.
@Suite
struct SequenceLastFunctionTests {
    @Test func testSequenceLastFamilyResolvesToCanonicalSource() throws {
        let ctx = try semaContext(from: """
        fun final(values: Sequence<Int>): Int {
            return values.last()
        }

        fun finalMatching(values: Sequence<Int>): Int {
            return values.last { it > 1 }
        }

        fun finalOrNull(values: Sequence<Int>): Int? {
            return values.lastOrNull()
        }

        fun finalMatchingOrNull(values: Sequence<Int>): Int? {
            return values.lastOrNull { it > 1 }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            Comment(rawValue: "Expected Sequence last family to type-check, got: \(errors.map { "\($0.code): \($0.message)" })")
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        // Bundled stdlib bodies share the AST with user code (and contain
        // their own `this.last()` calls on List receivers), so select the
        // user calls by the `values` receiver name.
        for name in ["last", "lastOrNull"] {
            for arity in 0...1 {
                let callExprID = try #require(firstExprID(in: ast) { _, expr in
                    guard case let .memberCall(receiver, callee, _, arguments, _) = expr,
                          ctx.interner.resolve(callee) == name,
                          arguments.count == arity,
                          case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
                    else { return false }
                    return receiverName == ctx.interner.intern("values")
                }, "Expected \(name) member call with \(arity) args")

                let binding = try #require(sema.bindings.callBinding(for: callExprID))
                let chosenCallee = binding.chosenCallee
                let fqName = try #require(sema.symbols.symbol(chosenCallee)?.fqName)
                    .map { ctx.interner.resolve($0) }
                #expect(fqName == ["kotlin", "sequences", name])
                #expect(
                    sema.symbols.isSourceBackedSymbol(chosenCallee),
                    "Expected Sequence.\(name) to resolve to bundled source"
                )
                #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil)
            }
        }
    }
}
