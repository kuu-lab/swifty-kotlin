#if canImport(Testing)
@testable import CompilerCore
import Foundation
import RuntimeABI
import Testing
@testable import CompilerTestSupport

/// RF-LOWER-CALL-008: pin the *symbol-based* preservation of the List
/// transform/filter higher-order functions.
///
/// KSP-421 moved `map` / `mapIndexed` / `mapNotNull` / `mapIndexedNotNull` /
/// `flatMap` / `flatMapIndexed` / `flatten`, the `*To` destination variants,
/// and the `filter` family to `Stdlib/kotlin/collections/ListHOF.kt` /
/// `ListFilterHOF.kt`, and deleted every `kotlin.collections.List` entry from
/// `StdlibSurfaceSpec`. The source-backed call policy
/// (RF-LOWER-CALL-007) kept protecting all seventeen names through a name
/// allowlist, while the rewrite branches eight of them guarded could no
/// longer fire on a List receiver — `collectionHOFRuntimeName(ownerKind:
/// .list, ...)` had nothing left to return for `mapTo` / `mapIndexedTo` /
/// `mapNotNullTo` / `mapIndexedNotNullTo` / `flatMapTo` / `flatMapIndexedTo` /
/// `mapIndexedNotNull` / `filterNotNull`. RF-LOWER-CALL-008 removed those
/// eight from the policy and deleted the dead branches in
/// `+CallRewriteHOFTransforms.swift` / `+CallRewriteHandlers.swift` that only
/// they shadowed, so the resolved Kotlin declaration now survives because
/// nothing claims it, rather than because its name is listed.
///
/// The other nine names in the family stay in the allowlist, because the same
/// interned name still selects a *live* rewrite for a different receiver
/// kind: `map` / `filter` / `flatMap` for the Map receiver rewrite in
/// `+CallRewriteHandlers.swift` (`kk_map_map` / `kk_map_filter` /
/// `kk_map_flatMap`), `mapIndexed` / `mapNotNull` / `filterIndexed` /
/// `filterNot` for the Range/progression rewrite in
/// `+VirtualCallRewrite+Range.swift` (`__kk_range_mapIndexed` and friends —
/// `RangeHOF.kt` implements these on `IntRange`/`IntProgression` too, so they
/// really do resolve source-backed there), and `flatMapIndexed` / `flatten`
/// for the Sequence pipeline/terminal rewrites. Dropping any of those nine
/// would hand that *other* receiver's source-backed declaration to the
/// rewrite it currently shadows — a regression this task must not cause.
///
/// These tests keep both halves falsifiable: `listHOFSurfaceHasNoTransformOrFilterEntry`
/// fails the moment a `.list` runtime link reappears for one of the
/// seventeen names (which would silently resurrect a rewrite the deleted
/// branches used to perform), `listTransformFilterCallsSurviveCollectionLiteralLowering`
/// fails if any of them stops surviving lowering on a List receiver, and
/// `sharedTransformNamesStayPreservedForMapReceivers` /
/// `sharedTransformNamesStayPreservedForRangeReceivers` fail if the nine
/// still-shared names are dropped from the allowlist as well.
@Suite
struct ListTransformFilterPreservationTests {
    /// The List transform/filter member names RF-LOWER-CALL-008 covers.
    private static let listTransformFilterNames = [
        "map", "mapIndexed", "mapNotNull", "mapIndexedNotNull",
        "mapTo", "mapIndexedTo", "mapNotNullTo", "mapIndexedNotNullTo",
        "flatMap", "flatMapIndexed", "flatMapTo", "flatMapIndexedTo", "flatten",
        "filter", "filterNot", "filterNotNull", "filterIndexed",
    ]

    /// Match runtime operation families, including retired bridges without an ABI
    /// declaration. The literal List factory is outside this member-name family.
    private static func isListTransformRuntimeCallee(_ name: String) -> Bool {
        guard let operation = LoweringTestRuntime.operation(of: name),
              operation.hasPrefix("list_") else { return false }
        let member = String(operation.dropFirst("list_".count))
        return listTransformFilterNames.contains { member == $0 || member.hasPrefix($0) }
    }

    /// Every `.call` in `body` named `name`, with its resolved symbol.
    private static func calls(
        named name: String,
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(argumentCount: Int, symbol: SymbolID?)] {
        body.compactMap { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  callee == interner.intern(name)
            else { return nil }
            return (arguments.count, symbol)
        }
    }

    // MARK: - the precondition that makes the deleted rewrites unreachable

    /// The deletion in `+CallRewriteHOFTransforms.swift` /
    /// `+CallRewriteHandlers.swift` rests on `StdlibSurfaceSpec` carrying no
    /// `kotlin.collections.List` runtime link for any of these seventeen
    /// names — not just the eight RF-LOWER-CALL-008 dropped from the
    /// allowlist. Re-adding one would mean a List rewrite is wanted again,
    /// and this test is the place that says so.
    @Test
    func listHOFSurfaceHasNoTransformOrFilterEntry() {
        for name in Self.listTransformFilterNames {
            let specs = StdlibSurfaceSpec.collectionHOFSpecs(ownerKind: .list, memberName: name)
            #expect(
                specs.isEmpty,
                """
                List.\(name) regained a runtime surface spec \
                (\(specs.map(\.runtimeLinkName))); RF-LOWER-CALL-008 removed the \
                lowering branch that consumed it
                """
            )
        }
    }

    // This legacy callback route intentionally serves only List.forEach.
    // A future runtime-backed List HOF needs an explicitly reviewed route
    // rather than silently reactivating the retired generic fallback.
    @Test
    func listHOFSurfaceContainsOnlyForEachAndCoreRewriteKeepsItsShape() throws {
        let listSpecs = StdlibSurfaceSpec.collectionHOFMembers.filter { $0.ownerKind == .list }
        #expect(listSpecs.map(\.memberName) == ["forEach"])
        let spec = try #require(listSpecs.first)
        #expect(spec.arity.minimum == 1)
        #expect(spec.arity.maximum == 1)

        let interner = StringInterner()
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let lookup = registry.lookupRegistry.tables
        let listForEach = try #require(lookup.collectionHOFRuntimeName(
            ownerKind: .list, callee: lookup.forEachName, arity: 1
        ))
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let receiver = arena.appendTemporary(type: nil)
        let callback = arena.appendTemporary(type: nil)
        let environment = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)

        for hasEnvironment in [false, true] {
            for hasResult in [false, true] {
                for canThrow in [false, true] {
                    var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                    state.listExprIDs.insert(receiver.rawValue)
                    // List must still win over the live range fallback.
                    state.rangeExprIDs.insert(receiver.rawValue)
                    let prefixRange = makeRange(start: 1, end: 2)
                    let callRange = makeRange(start: 3, end: 7)
                    var body: KIRLoweringEmitContext = [.label(7)]
                    body.instructionLocations = [prefixRange]
                    body.currentSourceRange = callRange
                    let originalArgs = hasEnvironment ? [receiver, callback, environment] : [receiver, callback]
                    try #require(registry.constructionPass.rewriteCoreHigherOrderCollectionCall(
                        callee: lookup.forEachName, arguments: originalArgs,
                        result: hasResult ? result : nil, canThrow: canThrow,
                        thrownResult: canThrow ? thrown : nil,
                        module: module, lookup: lookup, state: &state, loweredBody: &body
                    ))
                    let instructions = Array(body.dropFirst())
                    #expect(body.first == .label(7))
                    let expectedLocations: [SourceRange?] = [prefixRange] + Array(repeating: callRange, count: instructions.count)
                    #expect(body.instructionLocations == expectedLocations)
                    #expect(instructions.count == (hasEnvironment ? 1 : 2) + (hasResult ? 1 : 0))
                    let callIndex = hasEnvironment ? 0 : 1
                    let env: KIRExprID
                    if hasEnvironment {
                        env = environment
                    } else if case let .constValue(zero, .intLiteral(0)) = try #require(instructions.first) {
                        env = zero
                    } else {
                        Issue.record("Expected the original zero environment constant")
                        continue
                    }
                    try #require(instructions.indices.contains(callIndex))
                    if case let .call(_, callee, args, temporary?, throwsCall, thrownResult, _, _) = instructions[callIndex] {
                        #expect(callee == listForEach)
                        #expect(args == [receiver, callback, env])
                        #expect(throwsCall == canThrow)
                        #expect(thrownResult == (canThrow ? thrown : nil))
                        #expect(!state.listExprIDs.contains(temporary.rawValue))
                        #expect(!state.listExprIDs.contains(result.rawValue))
                        if hasResult {
                            #expect(instructions.last == .copy(from: temporary, to: result))
                        }
                    } else {
                        Issue.record("Expected the live List forEach call")
                    }
                }
            }
        }

        // All twelve retired core dispatch names must fall through unchanged,
        // even with both List and Range provenance; other rewrite routes may
        // still handle these names. List-only map also remains source-backed.
        let retired = [
            lookup.filterName, lookup.filterNotName, lookup.mapNotNullName,
            lookup.onEachName, lookup.flatMapName, lookup.flatMapIndexedName,
            lookup.anyName, lookup.noneName, lookup.allName,
            lookup.mapValuesName, lookup.mapKeysName, lookup.toListName,
        ]
        for name in retired + [lookup.mapName] {
            for count in 0...4 {
                for markRange in [false, true] where !markRange || name != lookup.mapName {
                    var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                    state.listExprIDs.insert(receiver.rawValue)
                    if markRange { state.rangeExprIDs.insert(receiver.rawValue) }
                    var body: KIRLoweringEmitContext = []
                    let candidates = [receiver, callback, environment, thrown]
                    #expect(!registry.constructionPass.rewriteCoreHigherOrderCollectionCall(
                        callee: name, arguments: Array(candidates.prefix(count)), result: result,
                        canThrow: false, thrownResult: nil, module: module, lookup: lookup,
                        state: &state, loweredBody: &body
                    ))
                    #expect(body.isEmpty)
                    #expect(state.listExprIDs == [receiver.rawValue])
                }
            }
        }
    }

    @Test(arguments: ["map", "forEach", "charForEach"])
    func coreRangeHOFKeepsOperandsResultAndSourceLocations(route: String) throws {
        let interner = StringInterner()
        let registry = CollectionLiteralLoweringRegistry(interner: interner)
        let lookup = registry.lookupRegistry.tables
        let arena = KIRArena()
        let module = KIRModule(files: [], arena: arena)
        let receiver = arena.appendTemporary(type: nil)
        let callback = arena.appendTemporary(type: nil)
        let environment = arena.appendTemporary(type: nil)
        let result = arena.appendTemporary(type: nil)
        let thrown = arena.appendTemporary(type: nil)
        let isMap = route == "map"
        let callee = isMap ? lookup.mapName : lookup.forEachName
        let expected = isMap ? lookup.kkRangeMapName
            : (route == "charForEach" ? lookup.kkCharRangeForEachName : lookup.kkRangeForEachName)
        let prefixRange = makeRange(start: 1, end: 2)
        let callRange = makeRange(start: 3, end: 7)
        for hasEnvironment in [false, true] {
            for hasResult in [false, true] {
                for canThrow in [false, true] {
                    var state = CollectionLiteralLoweringSupport.CollectionRewriteState()
                    state.rangeExprIDs.insert(receiver.rawValue)
                    if isMap { state.listExprIDs.insert(receiver.rawValue) }
                    if route == "charForEach" { state.charRangeExprIDs.insert(receiver.rawValue) }
                    var body: KIRLoweringEmitContext = [.label(7)]
                    body.instructionLocations = [prefixRange]
                    body.currentSourceRange = callRange
                    let args = hasEnvironment ? [receiver, callback, environment] : [receiver, callback]
                    try #require(registry.constructionPass.rewriteCoreHigherOrderCollectionCall(
                        callee: callee, arguments: args, result: hasResult ? result : nil,
                        canThrow: canThrow, thrownResult: canThrow ? thrown : nil,
                        module: module, lookup: lookup, state: &state, loweredBody: &body
                    ))
                    let emitted = Array(body.dropFirst())
                    let callIndex = hasEnvironment ? 0 : 1
                    try #require(emitted.count == callIndex + 1 + (hasResult ? 1 : 0))
                    let env: KIRExprID
                    if hasEnvironment { env = environment }
                    else if case let .constValue(zero, .intLiteral(0)) = emitted[0] { env = zero }
                    else { Issue.record("Expected zero environment"); continue }
                    guard case let .call(_, target, forwarded, temporary?, throwsCall, thrownResult, _, _) = emitted[callIndex] else {
                        Issue.record("Expected range HOF call"); continue
                    }
                    #expect(target == expected && forwarded == [receiver, callback, env])
                    #expect(throwsCall == canThrow && thrownResult == (canThrow ? thrown : nil))
                    #expect(state.listExprIDs.contains(temporary.rawValue) == (isMap && hasResult))
                    #expect(state.listExprIDs.contains(result.rawValue) == (isMap && hasResult))
                    if hasResult { #expect(emitted.last == .copy(from: temporary, to: result)) }
                    #expect(body.first == .label(7))
                    let expectedLocations: [SourceRange?] = [prefixRange] + Array(repeating: callRange, count: emitted.count)
                    #expect(body.instructionLocations == expectedLocations)
                }
            }
        }
    }

    /// No synthetic stub may shadow the bundled declarations either: a synthetic
    /// symbol is not source-backed, so it would bypass the preservation path
    /// entirely and be lowered through its `externalLinkName`.
    ///
    /// Both fully-qualified shapes are checked, because the two producers differ:
    /// `HeaderHelpers+SyntheticListTransformMembers.swift` registers *members*
    /// under `kotlin.collections.List.<name>`, while `ListHOF.kt` /
    /// `ListFilterHOF.kt` declare *extensions* under `kotlin.collections.<name>`.
    /// The non-empty assertion is the positive control: without it, a wrong
    /// prefix would make the synthetic check pass by looking at nothing.
    @Test
    func bundledStdlibLeavesNoSyntheticListTransformOverload() throws {
        let ctx = try kirContext(from: "fun main() { val xs = listOf(1, 2).map { it * 2 } }", moduleName: "ListTransformSyntheticSurface", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let collectionsFQName = ["kotlin", "collections"].map(ctx.interner.intern)
        let listFQName = collectionsFQName + [ctx.interner.intern("List")]
        for name in Self.listTransformFilterNames {
            let memberName = ctx.interner.intern(name)
            let candidates = sema.symbols.lookupAll(fqName: listFQName + [memberName])
                + sema.symbols.lookupAll(fqName: collectionsFQName + [memberName])
            #expect(
                !candidates.isEmpty,
                """
                \(name): neither kotlin.collections.List.\(name) nor \
                kotlin.collections.\(name) resolves, so the synthetic check \
                below would be vacuous
                """
            )
            let synthetic = candidates
                .filter { sema.symbols.symbol($0)?.flags.contains(.synthetic) == true }
            #expect(
                synthetic.isEmpty,
                "\(name) must have no synthetic overload alongside the bundled stdlib"
            )
        }
    }

    // MARK: - representative shapes keep their resolved declaration

    /// 通常 / indexed / nullable 要素 / 捕捉 lambda / destination (`*To`) shapes.
    /// Each entry is (case label, callee name, Kotlin statement). Destinations
    /// use an explicit destination type only where the transform result itself
    /// is not otherwise target-typed.
    private static let representativeShapes: [(label: String, callee: String, statement: String)] = [
        ("plain", "map", "val plain = listOf(1, 2, 3).map { it * 2 }"),
        ("capturing", "map", "val bias = 10; val captured = listOf(1, 2, 3).map { it + bias }"),
        ("indexed", "mapIndexed", "val indexed = listOf(1, 2, 3).mapIndexed { i, v -> i + v }"),
        (
            "indexedNotNull",
            "mapIndexedNotNull",
            "val indexedNotNull = listOf(1, 2, 3).mapIndexedNotNull { i, v -> if (i == 0) null else i + v }"
        ),
        ("nullableElements", "mapNotNull", "val nullableElements = listOf(1, null, 3).mapNotNull { it }"),
        ("filterNotNull", "filterNotNull", "val kept = listOf(1, null, 3).filterNotNull()"),
        ("flatMap", "flatMap", "val flat = listOf(1, 2).flatMap { listOf(it, it) }"),
        ("flatMapIndexed", "flatMapIndexed", "val flatIndexed = listOf(1, 2).flatMapIndexed { i, v -> listOf(i, v) }"),
        ("flatten", "flatten", "val flattened = listOf(listOf(1, 2), listOf(3)).flatten()"),
        ("filter", "filter", "val positive = listOf(1, 2, 3).filter { it > 1 }"),
        ("filterNot", "filterNot", "val notPositive = listOf(1, 2, 3).filterNot { it > 1 }"),
        ("filterIndexed", "filterIndexed", "val tail = listOf(1, 2, 3).filterIndexed { i, _ -> i > 0 }"),
        (
            "mapToTargetTypedEmptyDestination",
            "mapTo",
            "val dest: MutableList<Int> = listOf(1, 2).mapTo(mutableListOf()) { it * 2 }"
        ),
        (
            "mapIndexedTo",
            "mapIndexedTo",
            "val destIndexed = listOf(1, 2).mapIndexedTo(mutableListOf<Int>()) { i, v -> i + v }"
        ),
        (
            "mapNotNullTo",
            "mapNotNullTo",
            "val destNotNull = listOf(1, null).mapNotNullTo(mutableListOf<Int>()) { it }"
        ),
        (
            "mapIndexedNotNullTo",
            "mapIndexedNotNullTo",
            """
            val destIndexedNotNull = listOf(1, 2, 3).mapIndexedNotNullTo(mutableListOf<Int>()) { i, v -> \
            if (i == 0) null else i + v }
            """
        ),
        (
            "flatMapTo",
            "flatMapTo",
            "val destFlat = listOf(1, 2).flatMapTo(mutableListOf<Int>()) { listOf(it) }"
        ),
        (
            "flatMapIndexedTo",
            "flatMapIndexedTo",
            "val destFlatIndexed = listOf(1, 2).flatMapIndexedTo(mutableListOf<Int>()) { i, v -> listOf(i, v) }"
        ),
    ]

    /// The call keeps its resolved symbol and no `kk_list_<transform>` callee
    /// appears, on the production source path.
    @Test(arguments: representativeShapes)
    func listTransformFilterCallsSurviveCollectionLiteralLowering(
        shape: (label: String, callee: String, statement: String)
    ) throws {
        let ctx = try kirContext(from: "fun main() { \(shape.statement) }", moduleName: "ListTransformPreserve\(shape.label)", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(shape.label) diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        let preserved = Self.calls(named: shape.callee, in: body, interner: ctx.interner)
        #expect(
            !preserved.isEmpty,
            "\(shape.label): `\(shape.callee)` must stay a source call; callees: \(callees)"
        )
        let rewritten = callees.filter(Self.isListTransformRuntimeCallee)
        #expect(
            rewritten.isEmpty,
            "\(shape.label): lowering must not redirect to a List transform runtime bridge; got \(rewritten)"
        )

        let sema = try #require(ctx.sema)
        for call in preserved {
            let symbolID = try #require(
                call.symbol,
                "\(shape.label): the preserved call must carry a resolved symbol"
            )
            #expect(
                sema.symbols.isSourceBackedSymbol(symbolID),
                "\(shape.label): `\(shape.callee)` must resolve to a source-backed declaration"
            )
            #expect(
                sema.symbols.symbol(symbolID)?.flags.contains(.synthetic) != true,
                "\(shape.label): `\(shape.callee)` must not resolve to a synthetic stub"
            )
            #expect(
                sema.symbols.externalLinkName(for: symbolID) == nil,
                "\(shape.label): `\(shape.callee)` must not carry an external link name"
            )
            let fileID = try #require(
                sema.symbols.sourceFileID(for: symbolID),
                "\(shape.label): missing source file for `\(shape.callee)`"
            )
            let sourcePath = ctx.sourceManager.path(of: fileID)
            #expect(
                sourcePath.hasPrefix("__bundled_kotlin/"),
                "\(shape.label): `\(shape.callee)` must come from the bundled stdlib; got \(sourcePath)"
            )
        }
    }

    // MARK: - the retained allowlist names are load-bearing

    /// `map` / `filter` / `flatMap` stayed in
    /// old source-backed allowlist because the
    /// same interned name also selects the Map receiver rewrite in
    /// `+CallRewriteHandlers.swift` (`kk_map_map`, `kk_map_filter`,
    /// `kk_map_flatMap`). Dropping them for the List family would hand the
    /// source-backed Map declarations to that rewrite — RF-LOWER-CALL-012's
    /// territory, not this task's.
    @Test(arguments: [
        ("map", "val mapped = mapOf(1 to \"a\").map { (k, v) -> \"$k$v\" }"),
        ("filter", "val kept = mapOf(1 to \"a\").filter { it.key > 0 }"),
        ("flatMap", "val flat = mapOf(1 to \"a\").flatMap { listOf(it.key) }"),
    ])
    func sharedTransformNamesStayPreservedForMapReceivers(
        shape: (callee: String, statement: String)
    ) throws {
        let ctx = try kirContext(from: "fun main() { \(shape.statement) }", moduleName: "MapReceiverPreserve\(shape.callee)", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(shape.callee) diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(
            !Self.calls(named: shape.callee, in: body, interner: ctx.interner).isEmpty,
            "Map.\(shape.callee) must stay a source call; callees: \(callees)"
        )
        #expect(
            !LoweringTestRuntime.operations(in: callees).contains("map_" + shape.callee),
            "Map.\(shape.callee) must not be handed to the runtime bridge; callees: \(callees)"
        )
    }

    /// `mapIndexed` / `mapNotNull` / `filterIndexed` / `filterNot` stayed in
    /// the allowlist because `RangeHOF.kt` implements all four on
    /// `IntRange`/`IntProgression` too, and
    /// `+VirtualCallRewrite+Range.swift` has a live, unconditional
    /// `__kk_range_*` rewrite for each — unlike the List family's dead
    /// `.list`-owner lookup, this one is not gated by a possibly-empty
    /// surface spec. Dropping any of these four for the List family would
    /// hand the source-backed Range declaration straight to that rewrite.
    @Test(arguments: [
        ("mapIndexed", "val mapped = (1..3).mapIndexed { i, v -> i + v }"),
        ("mapNotNull", "val mapped = (1..3).mapNotNull { if (it == 2) null else it }"),
        ("filterIndexed", "val kept = (1..3).filterIndexed { i, _ -> i > 0 }"),
        ("filterNot", "val kept = (1..3).filterNot { it > 1 }"),
    ])
    func sharedTransformNamesStayPreservedForRangeReceivers(
        shape: (callee: String, statement: String)
    ) throws {
        let ctx = try kirContext(from: "fun main() { \(shape.statement) }", moduleName: "RangeReceiverPreserve\(shape.callee)", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(shape.callee) diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(
            !Self.calls(named: shape.callee, in: body, interner: ctx.interner).isEmpty,
            "IntRange.\(shape.callee) must stay a source call; callees: \(callees)"
        )
        let rangeBridged = callees.filter {
            guard let operation = LoweringTestRuntime.operation(of: $0) else { return false }
            return operation.hasPrefix("range_") && operation.hasSuffix(shape.callee)
        }
        #expect(
            rangeBridged.isEmpty,
            "IntRange.\(shape.callee) must not be handed to the runtime bridge; got \(rangeBridged)"
        )
    }
}
#endif
