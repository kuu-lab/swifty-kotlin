#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct SourceBackedCallPreservationPolicyTests {
    private static func makePolicy() -> SourceBackedCallPreservationPolicy {
        SourceBackedCallPreservationPolicy()
    }

    @Test
    func nilSymbolIsUnresolved() {
        let (sema, _, _, _) = makeSemaModule()
        #expect(SourceBackedCalleeResolution(symbol: nil, sema: sema) == .unresolved)
    }

    @Test
    func missingSemaIsUnresolved() {
        let (_, symbols, _, interner) = makeSemaModule()
        let symbol = symbols.define(
            kind: .function,
            name: interner.intern("map"),
            fqName: [interner.intern("map")],
            declSite: nil,
            visibility: .public
        )
        #expect(SourceBackedCalleeResolution(symbol: symbol, sema: nil) == .unresolved)
    }

    @Test
    func symbolIDWithoutTableEntryIsUnknownSymbol() {
        let (sema, _, _, _) = makeSemaModule()
        let bogus = SymbolID(rawValue: 999_999)
        #expect(sema.symbols.symbol(bogus) == nil)
        #expect(SourceBackedCalleeResolution(symbol: bogus, sema: sema) == .unknownSymbol)
    }

    @Test
    func declarationWithSourceSiteIsSourceBacked() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(
            path: "fixture/Main.kt",
            contents: Data("fun map(x: Int) = x\n".utf8),
            origin: .user
        )
        let symbol = symbols.define(
            kind: .function,
            name: interner.intern("map"),
            fqName: [interner.intern("map")],
            declSite: SourceRange(
                start: SourceLocation(file: file, offset: 4),
                end: SourceLocation(file: file, offset: 7)
            ),
            visibility: .public
        )
        #expect(SourceBackedCalleeResolution(symbol: symbol, sema: sema) == .sourceBacked)
    }

    @Test
    func syntheticStubWithoutSourceSiteIsExternalBridge() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let symbol = symbols.define(
            kind: .function,
            name: interner.intern("map"),
            fqName: [interner.intern("map")],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        #expect(SourceBackedCalleeResolution(symbol: symbol, sema: sema) == .externalBridge)
    }

    @Test
    func importedLibraryDeclarationIsSourceBacked() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let symbol = symbols.define(
            kind: .function,
            name: interner.intern("map"),
            fqName: [interner.intern("lib"), interner.intern("map")],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        #expect(SourceBackedCalleeResolution(symbol: symbol, sema: sema) == .sourceBacked)
    }

    @Test
    func onlySourceBackedDeclarationsCanBePreserved() {
        let policy = Self.makePolicy()
        for resolution in [
            SourceBackedCalleeResolution.unresolved,
            .unknownSymbol,
            .externalBridge,
        ] {
            #expect(
                !policy.preserves(
                    resolution: resolution,
                    sequenceRuntimeRepresentation: .notSequence
                ),
                "\(resolution) must remain eligible for a runtime rewrite"
            )
        }
        #expect(
            policy.preserves(
                resolution: .sourceBacked,
                sequenceRuntimeRepresentation: .notSequence
            )
        )
    }

    @Test
    func sourceBackedDeclarationUsesRuntimeRepresentationEvidence() {
        let policy = Self.makePolicy()
        #expect(
            policy.preserves(
                resolution: .sourceBacked,
                sequenceRuntimeRepresentation: .sourceObject
            )
        )
        #expect(
            policy.preserves(
                resolution: .sourceBacked,
                sequenceRuntimeRepresentation: .notSequence
            )
        )
        #expect(
            !policy.preserves(
                resolution: .sourceBacked,
                sequenceRuntimeRepresentation: .runtimeBox
            )
        )
        #expect(
            !policy.preserves(
                resolution: .sourceBacked,
                sequenceRuntimeRepresentation: .unknown
            ),
            "an unclassified Sequence receiver must remain available to bridge routing"
        )
    }

    @Test
    func userFunctionsSharingMigratedNamesSurviveLowering() throws {
        let source = """
        fun flatten(x: Int): Int = x + 1
        fun map(sequence: Sequence<Int>): Int = 42

        class Bag(val items: List<Int>)

        fun Bag.count(): Int = items.size + 100

        fun main() {
            println(flatten(41))
            println(map(sequenceOf(1)))
            println(Bag(listOf(1, 2)).count())
        }
        """
        let ctx = try kirContext(from: source, moduleName: "SourceBackedPreservationShadowing", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try #require(ctx.kir)
        let kirCtx = KIRContext(
            diagnostics: ctx.diagnostics,
            options: ctx.options,
            interner: ctx.interner,
            sema: ctx.sema
        )
        module.scanFeatures()
        try CollectionLiteralLoweringPass().run(module: module, ctx: kirCtx)

        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("flatten"), "callees: \(callees)")
        #expect(callees.contains("map"), "callees: \(callees)")
        #expect(callees.contains("count"), "callees: \(callees)")
    }
}

/// RF-LOWER-CALL-001: pin the *production* routing of the `buildList` /
/// `buildSet` / `buildMap` DSL before RF-LOWER-CALL-004〜006 delete the legacy
/// `__kk_build_*` rewrite in `CollectionLiteralLoweringPass+CallRewriteFactories.swift`.
/// RF-LOWER-CALL-004 / -005 / -006 have since deleted every arm: none of the six
/// `__kk_build_{list,set,map}[_with_capacity]` names exists any more as a rewrite
/// target, a `RuntimeABISpec` entry, or a Runtime `@_cdecl`, and the rewrite block
/// itself is gone. All six stay in `legacyBuilderRuntimeOperations` below so the
/// negative assertions guard against their reintroduction. CALL-015 also retires
/// the shared Builder DSL lookup entry point.
///
/// `CollectionLiteralLoweringTests` covers the same three names, but every one
/// of those cases hand-builds `.call(...)` KIR against a
/// `KIRContext` without a `SemaModule`, which short-circuits
/// the old symbol guard.
/// They therefore prove only that the rewrite still exists — never that any
/// real Kotlin input reaches it.  The tests below drive the same pass from
/// source, so the deletion premises rest on the production path rather than on
/// the legacy conversion tests.
@Suite
struct BuilderDSLLoweringRoutingTests {
    /// The legacy runtime entry points the rewrite substitutes.  Matched
    /// exactly: the source-backed helper `__kk_builder_list_new` also starts
    /// with `__kk_build`.
    private static let legacyBuilderRuntimeOperations: Set<String> = [
        "build_list", "build_list_with_capacity",
        "build_set", "build_set_with_capacity",
        "build_map", "build_map_with_capacity",
    ]

    private static let builderDSLSource = """
    fun main() {
        val listNoCapacity = buildList { add(1) }
        val listWithCapacity = buildList(4) { add(2) }
        val setNoCapacity = buildSet { add("x") }
        val setWithCapacity = buildSet(4) { add("y") }
        val mapNoCapacity = buildMap { put("k", 1) }
        val mapWithCapacity = buildMap(4) { put("k", 2) }
    }
    """

    /// Every `.call` in `body` whose callee is one of the three builder names,
    /// paired with its argument count (1 = no capacity, 2 = capacity overload).
    private static func builderCalls(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(name: String, argumentCount: Int, symbol: SymbolID?)] {
        body.compactMap { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            let name = interner.resolve(callee)
            guard ["buildList", "buildSet", "buildMap"].contains(name) else { return nil }
            return (name, arguments.count, symbol)
        }
    }

    // MARK: - source-backed routing (the production path)

    /// All six overloads survive `CollectionLiteralLoweringPass` untouched, so
    /// the bundled `CollectionBuilders.kt` body is what the backend inlines.
    @Test
    func sourceBackedBuilderCallsSurviveCollectionLiteralLowering() throws {
        let ctx = try kirContext(from: Self.builderDSLSource, moduleName: "BuilderDSLRouting", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let initialModule = try #require(ctx.kir)
        let initialBody = try findKIRFunctionBody(named: "main", in: initialModule, interner: ctx.interner)
        let initialCalls = Self.builderCalls(in: initialBody, interner: ctx.interner)
        #expect(initialCalls.count == 6, "expected six builder calls; got \(initialCalls.count)")
        for call in initialCalls {
            let label = "\(call.name)/\(call.argumentCount)"
            let symbolID = try #require(call.symbol, "\(label): production KIR must carry a resolved symbol")
            let symbol = try #require(sema.symbols.symbol(symbolID), "\(label): symbol must be in the table")

            #expect(!symbol.flags.contains(.synthetic), "\(label) must not resolve to a synthetic stub")
            #expect(
                sema.symbols.externalLinkName(for: symbolID) == nil,
                "\(label) must not carry an external link name"
            )
            #expect(sema.symbols.isSourceBackedSymbol(symbolID), "\(label) must be source-backed")

            let fileID = try #require(sema.symbols.sourceFileID(for: symbolID), "\(label): missing source file")
            #expect(
                ctx.sourceManager.path(of: fileID) == "__bundled_kotlin/collections/CollectionBuilders.kt",
                "\(label) must resolve to CollectionBuilders.kt; got \(String(describing: ctx.sourceManager.path(of: fileID)))"
            )
        }

        // KSP-697's residual buildList stub must not even be registered
        // when the bundled stdlib is present, so overload resolution can
        // never pick it over the Kotlin declarations above.
        let packageFQName = ["kotlin", "collections"].map(ctx.interner.intern)
        for name in ["buildList", "buildSet", "buildMap"] {
            let syntheticOverloads = sema.symbols
                .lookupAll(fqName: packageFQName + [ctx.interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true }
            #expect(
                syntheticOverloads.isEmpty,
                "\(name) must have no synthetic overload alongside the bundled stdlib"
            )
        }

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let builderCalls = Self.builderCalls(in: body, interner: ctx.interner)

        let survivors = Set(builderCalls.map { "\($0.name)/\($0.argumentCount)" })
        #expect(
            survivors == [
                "buildList/1", "buildList/2",
                "buildSet/1", "buildSet/2",
                "buildMap/1", "buildMap/2",
            ],
            "every capacity/no-capacity overload must stay a source call; got: \(survivors)"
        )
        #expect(
            LoweringTestRuntime.operations(in: callees).isDisjoint(with: Self.legacyBuilderRuntimeOperations),
            "no __kk_build_* rewrite may reach production KIR; callees: \(callees)"
        )
    }

    /// User functions that merely share the DSL names — including the receiver
    /// lambda shape that would collide with the rewrite's `arguments.count == 2`
    /// capacity mapping — must be left alone.  `Tests/SharedFixtures/Kotlin/builder_dsl_shadowing.kt`
    /// only covers the `Int -> Int` shape, which never reaches the mapping.
    @Test
    func userDefinedBuilderNamedFunctionsAreNotRewritten() throws {
        let source = """
        fun buildList(capacity: Int, block: MutableList<Int>.() -> Unit): Int {
            val holder = mutableListOf<Int>()
            holder.block()
            return capacity + holder.size
        }

        fun buildSet(block: MutableList<Int>.() -> Unit): Int {
            val holder = mutableListOf<Int>()
            holder.block()
            return holder.size
        }

        fun main() {
            val a = buildList(3) { add(1); add(2) }
            val b = buildSet { add(9) }
        }
        """
        let ctx = try kirContext(from: source, moduleName: "BuilderDSLShadowing", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("buildList"), "the user buildList must stay; callees: \(callees)")
        #expect(callees.contains("buildSet"), "the user buildSet must stay; callees: \(callees)")
        #expect(
            LoweringTestRuntime.operations(in: callees).isDisjoint(with: Self.legacyBuilderRuntimeOperations),
            "a user function may never be rewritten to a runtime builder; callees: \(callees)"
        )
    }

    // MARK: - builder entry points require the bundled stdlib

    /// Both buildList overloads are supplied by CollectionBuilders.kt. Without
    /// that source, neither registry may recreate a synthetic entry point.
    @Test(arguments: ["buildList<Int> { add(1) }", "buildList<Int>(4) { add(2) }"])
    func noStdlibHasNoBuildListEntryPoint(expression: String) throws {
        let source = "fun main() { val result = \(expression) }"
        let ctx = try kirContext(
            from: source,
            expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)],
            moduleName: "BuilderDSLNoStdlib",
            emit: .kirDump,
            includeStdlib: false
        )

        let unresolved = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0023" }
        #expect(
            unresolved.contains { $0.message.contains("'buildList'") },
            "buildList must require stdlib source; diagnostics: \(ctx.diagnostics.diagnostics)"
        )
        _ = try #require(ctx.sema)
        #expect(ctx.symbol("kotlin.collections.buildList") == nil)
    }

    /// `buildSet` / `buildMap` have no residual synthetic stub, so without the
    /// bundled stdlib they do not resolve at all.  That is why neither rewrite
    /// had a fallback consumer to preserve: RF-LOWER-CALL-005 removed
    /// `__kk_build_set*` outright, and RF-LOWER-CALL-006 can do the same for
    /// `__kk_build_map*`.
    @Test
    func noStdlibHasNoBuildSetOrBuildMapEntryPoint() throws {
        let source = """
        fun main() {
            val a = buildSet<Int> { add(1) }
            val b = buildMap<String, Int> { put("k", 1) }
        }
        """
        let ctx = try kirContext(
            from: source,
            expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)],
            moduleName: "BuilderDSLNoStdlibSetMap",
            emit: .kirDump,
            includeStdlib: false
        )

        let unresolved = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0023" }
        #expect(
            unresolved.contains { $0.message.contains("'buildSet'") },
            "buildSet must be unresolved without stdlib; diagnostics: \(ctx.diagnostics.diagnostics)"
        )
        #expect(
            unresolved.contains { $0.message.contains("'buildMap'") },
            "buildMap must be unresolved without stdlib; diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }
}
#endif
