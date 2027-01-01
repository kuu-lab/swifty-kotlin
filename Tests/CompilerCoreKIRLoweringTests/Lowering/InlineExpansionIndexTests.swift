#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineExpansionIndexTests {
    @Test(arguments: ["emitted", "acyclic", "explicit", "auto", "unbound", "wide", "imported"], [false, true])
    func retainRecursiveAutoInlineBodiesPreservesOnlyEligibleDeclarations(mode: String, recording: Bool) throws {
        let (sema, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("primary")
        let primary = symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil,
            visibility: .public, flags: mode == "explicit" ? [.inlineFunction] : []
        )
        let otherName = interner.intern("other")
        let other = symbols.define(
            kind: .function, name: otherName, fqName: [otherName], declSite: nil,
            visibility: .public, flags: [.inlineFunction]
        )
        if mode != "unbound" {
            sema.bindings.bindDecl(DeclID(rawValue: 0), symbol: primary)
        }
        sema.bindings.bindDecl(DeclID(rawValue: 1), symbol: other)
        let body: [KIRInstruction] = mode == "acyclic" ? [.returnUnit] : [
            makeInlineFixtureCall(to: mode == "wide" ? other : primary,
                                  callee: mode == "wide" ? "other" : "primary", interner: interner),
        ]
        let primaryFunction = makeInlineFixtureFunction(
            "primary", symbol: primary.rawValue, interner: interner, types: types,
            body: body, isInline: mode != "imported", isInlineOnly: mode != "emitted" && mode != "imported"
        )
        var functions = [primaryFunction]
        if mode == "wide" {
            functions.append(makeInlineFixtureFunction(
                "other", symbol: other.rawValue, interner: interner, types: types,
                body: [makeInlineFixtureCall(to: primary, callee: "primary", interner: interner)],
                isInline: true, isInlineOnly: false
            ))
        }
        let module = makeInlineFixtureModule(functions)
        let imported = mode == "imported" ? ImportedInlineFunctionStore(functions: [primary: makeInlineFixtureFunction(
            "primary", symbol: primary.rawValue, interner: interner, types: types,
            body: body, isInline: true, isInlineOnly: true
        )]) : ImportedInlineFunctionStore()
        let index = InlineExpansionIndex(module: module, importedInlineFunctions: imported)
        func retain() { index.retainRecursiveAutoInlineBodies(module: module, sema: sema) }
        if recording {
            let (_, deps) = symbols.collectOverloadReads { retain() }
            #expect((deps.symbolVersions[primary] != nil) == (mode != "acyclic" && mode != "unbound" && mode != "imported"))
        } else {
            retain()
        }
        let result = try #require(index.allFunctionsBySymbol[primary])
        let mustRetain = mode == "auto" || mode == "wide"
        #expect(result.isInline == (!mustRetain && mode != "imported"))
        #expect(result.isInlineOnly == (mode != "emitted" && mode != "imported" && !mustRetain))
        #expect((index.inlineFunctionsBySymbol[primary] == nil) == mustRetain)
        #expect(module.arena.declarations.compactMap(\.function).map(\.symbol) == functions.map(\.symbol))
        if mode == "wide" {
            #expect(index.allFunctionsBySymbol[other]?.isInline == true)
            #expect(index.allFunctionsBySymbol[other]?.isInlineOnly == false)
        }
    }

    @Test
    func emittedInlineSourceNeedsNoRecursiveAutoBodyRetention() throws {
        let context = try kirContext(from: """
        inline fun emitted(value: Int): Int = value + 1
        fun caller(value: Int): Int = emitted(value)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let function = try #require(findAllKIRFunctions(in: module).first {
            context.interner.resolve($0.name) == "emitted"
        })
        #expect(function.isInline && !function.isInlineOnly)
        let before = module.dump(interner: context.interner, symbols: sema.symbols)
        let index = InlineExpansionIndex(module: module, importedInlineFunctions: ImportedInlineFunctionStore())
        index.retainRecursiveAutoInlineBodies(module: module, sema: sema)
        #expect(module.dump(interner: context.interner, symbols: sema.symbols) == before)
        #expect(index.inlineFunctionsBySymbol[function.symbol]?.isInline == true)
    }

    // MARK: - Classification

    @Test
    func testIndexClassifiesModuleImportedLambdaAndBodylessEntries() {
        let interner = StringInterner()
        let types = TypeSystem()
        let inlineDecl = makeInlineFixtureFunction(
            "regularInline", symbol: 1, interner: interner, types: types, isInline: true
        )
        let bodylessDecl = makeInlineFixtureFunction(
            "autoInline", symbol: 2, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        // A lambda body is just a module function that is not `inline`: it
        // lives in the module table but never becomes an expansion target.
        let lambdaBody = makeInlineFixtureFunction("caller$lambda", symbol: 3, interner: interner, types: types)
        let regularDecl = makeInlineFixtureFunction("helper", symbol: 4, interner: interner, types: types)
        let imported = makeInlineFixtureFunction("libInline", symbol: 5, interner: interner, types: types)

        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([inlineDecl, bodylessDecl, lambdaBody, regularDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore(functions: [imported.symbol: imported])
        )

        // Module `inline` declaration: expansion target, module origin, not bodyless.
        #expect(index.origins[inlineDecl.symbol] == .module)
        #expect(index.isExpansionTarget(inlineDecl.symbol))
        #expect(!index.isBodyless(inlineDecl.symbol))

        // Module `isInlineOnly`: expansion target, module origin, bodyless.
        #expect(index.origins[bodylessDecl.symbol] == .module)
        #expect(index.isBodyless(bodylessDecl.symbol))

        // Imported inline body: expansion target, imported origin, bodyless.
        #expect(index.origins[imported.symbol] == .imported)
        #expect(index.isExpansionTarget(imported.symbol))
        #expect(index.isBodyless(imported.symbol))
        // ...but never enters the module-declared table used by lambda resolution.
        #expect(index.allFunctionsBySymbol[imported.symbol] == nil)

        // Lambda body and regular module functions: module-declared, resolvable
        // for lambda expansion, never expansion targets and never bodyless.
        for function in [lambdaBody, regularDecl] {
            #expect(index.allFunctionsBySymbol[function.symbol]?.symbol == function.symbol)
            #expect(!index.isExpansionTarget(function.symbol))
            #expect(index.origins[function.symbol] == nil)
            #expect(!index.isBodyless(function.symbol))
        }
    }

    @Test
    func testImportedBodyDoesNotShadowAModuleDeclarationWithTheSameSymbol() {
        let interner = StringInterner()
        let types = TypeSystem()
        // A module declares symbol 9 non-inline; imported metadata carries an
        // inline body for the same symbol. The two tables keep their own
        // bodies: the target table gets the imported body while the module
        // table keeps the declaration.
        let moduleDecl = makeInlineFixtureFunction("shared", symbol: 9, interner: interner, types: types)
        let imported = makeInlineFixtureFunction(
            "shared", symbol: 9, interner: interner, types: types, isInline: true
        )

        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([moduleDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore(functions: [imported.symbol: imported])
        )

        // The target table holds the imported body; the module table keeps
        // the module's own declaration.
        #expect(index.inlineFunctionsBySymbol[SymbolID(rawValue: 9)]?.isInline == true)
        #expect(index.allFunctionsBySymbol[SymbolID(rawValue: 9)]?.isInline == false)
        #expect(index.origins[SymbolID(rawValue: 9)] == .imported)
        #expect(index.isBodyless(SymbolID(rawValue: 9)))
        // The frozen original for scheduling is the module declaration.
        #expect(index.originalBodies[SymbolID(rawValue: 9)]?.isInline == false)
    }

    // MARK: - Call-site target resolution

    @Test
    func testKnownSymbolCallBindsOnlyToItsOwnSnapshot() {
        let interner = StringInterner()
        let types = TypeSystem()
        let inlineDecl = makeInlineFixtureFunction(
            "withLock", symbol: 1, interner: interner, types: types, isInline: true
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([inlineDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName

        // A call whose known symbol is the inline declaration binds to it.
        #expect(index.inlineTarget(
            callSymbol: inlineDecl.symbol,
            callee: interner.intern("withLock"),
            inlineFunctionsByName: byName,
        )?.symbol == inlineDecl.symbol)
    }

    @Test
    func testKnownSymbolCallIsNeverRedirectedToSameNamedFallback() {
        let interner = StringInterner()
        let types = TypeSystem()
        // `Mutex.withLock` (inline target) and `Lock.withLock` (different
        // symbol, not in the module's inline table) share a name (KSP-1011).
        let mutexWithLock = makeInlineFixtureFunction(
            "withLock", symbol: 1, interner: interner, types: types, isInline: true
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([mutexWithLock]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName
        let unrelatedSymbol = SymbolID(rawValue: 99)

        // The by-name table does contain a unique `withLock` candidate, but a
        // call whose symbol is *known* and not an expansion target must not
        // take it.
        #expect(byName[interner.intern("withLock")] == [mutexWithLock.symbol])
        #expect(index.inlineTarget(
            callSymbol: unrelatedSymbol,
            callee: interner.intern("withLock"),
            inlineFunctionsByName: byName,
        ) == nil)
    }

    @Test
    func testSymbolUnknownCallUsesOnlyAUniqueNameCandidate() {
        let interner = StringInterner()
        let types = TypeSystem()
        let only = makeInlineFixtureFunction("unique", symbol: 1, interner: interner, types: types, isInline: true)
        let first = makeInlineFixtureFunction(
            "overloaded", symbol: 2, interner: interner, types: types, isInline: true
        )
        let second = makeInlineFixtureFunction(
            "overloaded", symbol: 3, interner: interner, types: types, isInline: true,
            params: [KIRParameter(symbol: SymbolID(rawValue: 30), type: types.intType)]
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([only, second, first]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName
        #expect(index.inlineTarget(
            callSymbol: nil,
            callee: interner.intern("unique"),
            inlineFunctionsByName: byName,
        )?.symbol == only.symbol)
        #expect(byName[first.name] == [first.symbol, second.symbol])
        #expect(index.inlineTarget(
            callSymbol: nil,
            callee: interner.intern("overloaded"),
            inlineFunctionsByName: byName,
        ) == nil)
        #expect(index.inlineTarget(
            callSymbol: nil,
            callee: interner.intern("missing"),
            inlineFunctionsByName: byName,
        ) == nil)
    }

    @Test
    func testRepeatedBindingFactsKeepTheirDistinctBodiesAndDeferredFailures() {
        let interner = StringInterner()
        let types = TypeSystem()
        let first = makeInlineFixtureFunction("first", symbol: 1, interner: interner, types: types, isInline: true)
        let second = makeInlineFixtureFunction("second", symbol: 2, interner: interner, types: types, isInline: true)
        let deferredExplicit = SymbolID(rawValue: 3)
        let deferredNamed = SymbolID(rawValue: 4)
        let explicitName = interner.intern("deferredExplicit")
        let namedName = interner.intern("deferredNamed")
        let store = ImportedInlineFunctionStore()
        store.register(.init(path: "unavailable-explicit.kirbin", signature: nil, name: explicitName),
                       for: deferredExplicit)
        store.register(.init(path: "unavailable-named.kirbin", signature: nil, name: namedName),
                       for: deferredNamed)
        let index = InlineExpansionIndex(module: makeInlineFixtureModule([first, second]),
                                         importedInlineFunctions: store)
        var byName = index.inlineFunctionsByName
        let ambiguous = interner.intern("ambiguous")
        byName[ambiguous] = [first.symbol, second.symbol]
        for _ in 0..<64 {
            for function in [first, second] {
                #expect(index.inlineTarget(callSymbol: function.symbol, callee: function.name,
                                           inlineFunctionsByName: byName)?.symbol == function.symbol)
                #expect(index.inlineTarget(callSymbol: nil, callee: function.name,
                                           inlineFunctionsByName: byName)?.symbol == function.symbol)
            }
            #expect(index.inlineTarget(callSymbol: SymbolID(rawValue: 99), callee: first.name,
                                       inlineFunctionsByName: byName) == nil)
            #expect(index.inlineTarget(callSymbol: nil, callee: interner.intern("missing"),
                                       inlineFunctionsByName: byName) == nil)
            #expect(index.inlineTarget(callSymbol: nil, callee: ambiguous,
                                       inlineFunctionsByName: byName) == nil)
        }
        // The same route must fetch the current snapshot, not a cached body.
        var expanded = first
        expanded.replaceBody([.nop, .returnUnit], locations: [nil, nil])
        index.recordExpansion(of: first.symbol, to: expanded)
        #expect(index.inlineTarget(callSymbol: first.symbol, callee: first.name,
                                   inlineFunctionsByName: byName)?.body == expanded.body)
        #expect(index.inlineTarget(callSymbol: nil, callee: first.name,
                                   inlineFunctionsByName: byName)?.body == expanded.body)
        #expect(index.inlineTarget(callSymbol: second.symbol, callee: second.name,
                                   inlineFunctionsByName: byName)?.body == second.body)

        // A failed materialization changes the input facts. Even an older
        // caller's name table must not reuse a descriptor decision as a body.
        #expect(index.inlineTarget(callSymbol: deferredExplicit, callee: explicitName,
                                   inlineFunctionsByName: byName) == nil)
        #expect(index.inlineTarget(callSymbol: nil, callee: namedName,
                                   inlineFunctionsByName: byName) == nil)
        #expect(store.failedSymbols == [deferredExplicit, deferredNamed])
        #expect(index.inlineTarget(callSymbol: deferredExplicit, callee: explicitName,
                                   inlineFunctionsByName: byName) == nil)
        #expect(index.inlineTarget(callSymbol: nil, callee: namedName,
                                   inlineFunctionsByName: byName) == nil)
        #expect(index.inlineFunctionsByName[explicitName] == nil)
        #expect(index.inlineFunctionsByName[namedName] == nil)
    }

    // MARK: - Bodyless dependency edges

    @Test
    func testBodylessCalleesTracksResolvedSymbolEdgesOnly() {
        let interner = StringInterner()
        let types = TypeSystem()
        let bodyless = SymbolID(rawValue: 10)
        let bodylessDecl = makeInlineFixtureFunction(
            "gone", symbol: 10, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let regular = SymbolID(rawValue: 11)
        let caller = makeInlineFixtureFunction(
            "caller", symbol: 12, interner: interner, types: types,
            body: [
                makeInlineFixtureCall(to: bodyless, callee: "gone", interner: interner),
                // A symbol-unknown call to the same name is a call-site
                // fallback concern, not a dependency edge.
                makeInlineFixtureCall(to: nil, callee: "gone", interner: interner),
                // A resolved call to a non-bodyless callee is no edge either.
                makeInlineFixtureCall(to: regular, callee: "helper", interner: interner),
            ]
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([bodylessDecl, caller]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        #expect(index.bodylessCallees(of: caller.symbol) == [bodyless])
        #expect(index.pendingBodylessCallers(interner: interner) == [caller.symbol])
    }

    @Test
    func testBodylessCalleesIgnoresSelfCalls() {
        let interner = StringInterner()
        let types = TypeSystem()
        let recursive = makeInlineFixtureFunction(
            "selfCall", symbol: 10, interner: interner, types: types,
            body: [makeInlineFixtureCall(to: SymbolID(rawValue: 10), callee: "selfCall", interner: interner)],
            isInline: true, isInlineOnly: true
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([recursive]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        #expect(index.bodylessCallees(of: recursive.symbol).isEmpty)
        #expect(index.pendingBodylessCallers(interner: interner).isEmpty)
    }

    @Test
    func testPendingEdgesFollowTheCurrentSnapshotAfterWriteBack() {
        let interner = StringInterner()
        let types = TypeSystem()
        let bodyless = SymbolID(rawValue: 10)
        let bodylessDecl = makeInlineFixtureFunction(
            "gone", symbol: 10, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let caller = makeInlineFixtureFunction(
            "caller", symbol: 12, interner: interner, types: types,
            body: [makeInlineFixtureCall(to: bodyless, callee: "gone", interner: interner)]
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([bodylessDecl, caller]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        #expect(index.pendingBodylessCallers(interner: interner) == [caller.symbol])

        // Simulates one scheduling round: the recorded expansion replaced the
        // bodyless call, so the symbol drops out of the pending set even
        // though its frozen original still contains it.
        var expanded = caller
        expanded.replaceBody([.returnUnit], locations: [nil])
        index.recordExpansion(of: caller.symbol, to: expanded)
        #expect(index.pendingBodylessCallers(interner: interner).isEmpty)
        #expect(index.bodylessCallees(of: caller.symbol).isEmpty)
        #expect(index.originalBodies[caller.symbol]?.body != expanded.body)
    }

    // MARK: - Deterministic ordering

    @Test
    func testNameCandidatesAreRefreshedAfterADeferredBodyFails() {
        let interner = StringInterner()
        let types = TypeSystem()
        let available = makeInlineFixtureFunction("shared", symbol: 3, interner: interner, types: types, isInline: true)
        let unavailable = SymbolID(rawValue: 2), earlier = SymbolID(rawValue: 1)
        let store = ImportedInlineFunctionStore()
        for symbol in [unavailable, earlier, available.symbol] {
            store.register(.init(path: "unavailable.kirbin", signature: nil, name: available.name), for: symbol)
        }
        let index = InlineExpansionIndex(module: makeInlineFixtureModule([available]), importedInlineFunctions: store)
        let before = index.inlineFunctionsByName
        #expect(before[available.name] == [available.symbol, earlier, unavailable])
        for symbol in [unavailable, earlier] {
            #expect(index.inlineTarget(callSymbol: symbol, callee: available.name, inlineFunctionsByName: before) == nil)
        }
        #expect(store.failedSymbols == [earlier, unavailable])
        let after = index.inlineFunctionsByName
        #expect(after[available.name] == [available.symbol])
        #expect(index.inlineTarget(callSymbol: nil, callee: available.name, inlineFunctionsByName: after)?.symbol == available.symbol)
    }

    @Test
    func testPendingOrderIsIndependentOfDeclarationAndInsertionOrder() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let bodyless = SymbolID(rawValue: 90)
        // Symbol raw values deliberately disagree with the name order so the
        // sorted output proves ordering came from the comparator, not the
        // dictionary's storage order.
        let spec: [(name: String, symbol: Int32, params: Int)] = [
            ("zeta", 30, 0),
            ("alpha", 20, 1),
            ("alpha", 10, 0),
            ("mid", 40, 0),
        ]
        func caller(_ name: String, _ symbol: Int32, _ paramCount: Int) -> KIRFunction {
            makeInlineFixtureFunction(
                name, symbol: symbol, interner: interner, types: types,
                body: [makeInlineFixtureCall(to: bodyless, callee: "gone", interner: interner)],
                params: (0 ..< paramCount).map {
                    KIRParameter(symbol: SymbolID(rawValue: Int32(1000 + $0)), type: types.intType)
                }
            )
        }
        let orderedDecls = spec.map { caller($0.name, $0.symbol, $0.params) }
        let reversedDecls = spec.reversed().map { caller($0.name, $0.symbol, $0.params) }
        let bodylessDecl = makeInlineFixtureFunction(
            "gone", symbol: 90, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )

        let forwardIndex = InlineExpansionIndex(
            module: makeInlineFixtureModule(orderedDecls + [bodylessDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let reversedIndex = InlineExpansionIndex(
            module: makeInlineFixtureModule(reversedDecls + [bodylessDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        // Expected order: "alpha" 0-param (sym 10), "alpha" 1-param (sym 20),
        // "mid" (sym 40), "zeta" (sym 30) -- name, then param count, then
        // source range, then symbol.
        let expected = [SymbolID(rawValue: 10), SymbolID(rawValue: 20), SymbolID(rawValue: 40), SymbolID(rawValue: 30)]
        #expect(forwardIndex.pendingBodylessCallers(interner: interner) == expected)
        #expect(reversedIndex.pendingBodylessCallers(interner: interner) == expected)
        let orderedRoots = [expected[0], expected[1], bodyless, expected[2], expected[3]]
        #expect(forwardIndex.snapshotOrderedBodies(interner: interner).map(\.symbol) == orderedRoots)
        #expect(reversedIndex.snapshotOrderedBodies(interner: interner).map(\.symbol) == orderedRoots)
    }

    @Test
    func testSnapshotExpansionOrderUsesSymbolAsFinalTiebreaker() {
        let interner = StringInterner()
        let types = TypeSystem()
        // Same name/arity/range: symbol is the total-order tiebreaker.
        let high = makeInlineFixtureFunction("same", symbol: 50, interner: interner, types: types)
        let low = makeInlineFixtureFunction("same", symbol: 40, interner: interner, types: types)

        #expect(InlineExpansionIndex.snapshotExpansionOrder(low, high, interner: interner))
        #expect(!InlineExpansionIndex.snapshotExpansionOrder(high, low, interner: interner))

        // A range-less function precedes a ranged one when name/arity agree.
        let ranged = makeInlineFixtureFunction("same", symbol: 60, interner: interner, types: types,
                                  sourceRange: SourceRange(start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
                                                           end: SourceLocation(file: FileID(rawValue: 0), offset: 5)))
        #expect(InlineExpansionIndex.snapshotExpansionOrder(low, ranged, interner: interner))
        #expect(!InlineExpansionIndex.snapshotExpansionOrder(ranged, low, interner: interner))
        let invalid = KIRFunction(symbol: SymbolID(rawValue: 70), name: InternedString(rawValue: -1), params: [], returnType: types.unitType,
                                  body: [.returnUnit], isSuspend: false, isInline: false)
        let index = InlineExpansionIndex(module: makeInlineFixtureModule([ranged, high, invalid, low]), importedInlineFunctions: ImportedInlineFunctionStore())
        #expect(index.snapshotOrderedBodies(interner: interner).map(\.symbol) == [invalid.symbol, low.symbol, high.symbol, ranged.symbol])
    }

    // MARK: - Mandatory-expansion contract

    @Test
    func testMandatoryExpansionCallRequiresABodylessBinding() {
        let interner = StringInterner()
        let types = TypeSystem()
        let bodyless = makeInlineFixtureFunction(
            "autoInline", symbol: 10, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let regularInline = makeInlineFixtureFunction(
            "explicitInline", symbol: 11, interner: interner, types: types, isInline: true
        )
        let plainDecl = makeInlineFixtureFunction("helper", symbol: 12, interner: interner, types: types)
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([bodyless, regularInline, plainDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName

        // A symbol-known call is mandatory iff its symbol is bodyless.
        #expect(index.isMandatoryExpansionCall(
            callSymbol: bodyless.symbol, callee: interner.intern("autoInline"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: regularInline.symbol, callee: interner.intern("explicitInline"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // A regular `inline` body is emitted, so leaving its call behind is
        // legal -- the same goes for calls that never were expansion targets.
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: plainDecl.symbol, callee: interner.intern("helper"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // A known non-target symbol is never redirected to the by-name
        // table, even when a same-named bodyless candidate exists
        // (KSP-1011): the call below names a non-bodyless `autoInline`.
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: SymbolID(rawValue: 99), callee: interner.intern("autoInline"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
    }

    @Test
    func testCallRetargetedAwayFromBodylessSymbolIsNotMandatory() {
        let interner = StringInterner()
        let types = TypeSystem()
        // Models the CallLowerer bridge rewrite: `Worker.execute` is an
        // imported (bodyless) inline function, but the emitted call's callee
        // text is the external bridge `kk_worker_execute` while `callSymbol`
        // still points at `execute`. Codegen binds by callee text, so this
        // call links against the runtime bridge -- leaving it is correct.
        let execute = makeInlineFixtureFunction(
            "execute", symbol: 10, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([execute]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName

        #expect(!index.isMandatoryExpansionCall(
            callSymbol: execute.symbol, callee: LoweringTestRuntime.callee("worker_execute", interner: interner),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // The same retargeted call still reports residue when its new callee
        // text names a unique bodyless target (name-based binding).
        #expect(index.isMandatoryExpansionCall(
            callSymbol: execute.symbol, callee: interner.intern("execute"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // An external link name is also an emitted identity: a call using it
        // still names the bodyless symbol and stays mandatory.
        #expect(index.isMandatoryExpansionCall(
            callSymbol: execute.symbol, callee: interner.intern("executeFixtureLink"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { $0 == execute.symbol ? "executeFixtureLink" : nil }
        ))
    }

    @Test
    func testSymbolUnknownMandatoryCallUsesOnlyAUniqueBodylessCandidate() {
        let interner = StringInterner()
        let types = TypeSystem()
        let bodyless = makeInlineFixtureFunction(
            "unique", symbol: 10, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let regularInline = makeInlineFixtureFunction(
            "regular", symbol: 11, interner: interner, types: types, isInline: true
        )
        let overloadA = makeInlineFixtureFunction(
            "overloaded", symbol: 12, interner: interner, types: types,
            isInline: true, isInlineOnly: true
        )
        let overloadB = makeInlineFixtureFunction(
            "overloaded", symbol: 13, interner: interner, types: types,
            isInline: true, isInlineOnly: true,
            params: [KIRParameter(symbol: SymbolID(rawValue: 130), type: types.intType)]
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([bodyless, regularInline, overloadA, overloadB]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let byName = index.inlineFunctionsByName

        #expect(index.isMandatoryExpansionCall(
            callSymbol: nil, callee: interner.intern("unique"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // The unique candidate is a regular inline function: not bodyless.
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: nil, callee: interner.intern("regular"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        // Both `overloaded` candidates are bodyless, but the call cannot
        // name either uniquely, so no residue verdict is possible.
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: nil, callee: interner.intern("overloaded"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
        #expect(!index.isMandatoryExpansionCall(
            callSymbol: nil, callee: interner.intern("missing"),
            inlineFunctionsByName: byName,
            interner: interner,
            externalLinkName: { _ in nil }
        ))
    }

    @Test
    func testRecursiveBodylessCalleesFindsSelfLoopMutualAndCycleEntry() {
        let interner = StringInterner()
        let types = TypeSystem()
        let selfCall = SymbolID(rawValue: 10)
        let even = SymbolID(rawValue: 11)
        let odd = SymbolID(rawValue: 12)
        let entry = SymbolID(rawValue: 13)
        let acyclic = SymbolID(rawValue: 14)
        let leaf = SymbolID(rawValue: 15)
        func bodylessDecl(
            _ name: String, _ symbol: SymbolID, calls: [(SymbolID, String)]
        ) -> KIRFunction {
            makeInlineFixtureFunction(
                name, symbol: symbol.rawValue, interner: interner, types: types,
                body: calls.map { makeInlineFixtureCall(to: $0.0, callee: $0.1, interner: interner) },
                isInline: true, isInlineOnly: true
            )
        }
        let decls = [
            // Self-loop: a one-node cycle.
            bodylessDecl("selfCall", selfCall, calls: [(selfCall, "selfCall")]),
            // Mutual recursion: a two-node cycle.
            bodylessDecl("even", even, calls: [(odd, "odd")]),
            bodylessDecl("odd", odd, calls: [(even, "even")]),
            // Not on a cycle itself, but every expansion lands in one.
            bodylessDecl("entry", entry, calls: [(even, "even")]),
            // Acyclic: reaches a plain leaf, never a cycle.
            bodylessDecl("acyclic", acyclic, calls: [(leaf, "leaf")]),
            makeInlineFixtureFunction("leaf", symbol: leaf.rawValue, interner: interner, types: types),
        ]
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule(decls),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        let recursive = index.recursiveBodylessCallees()
        #expect(recursive == [selfCall, even, odd, entry])
    }

    @Test
    func testRecursiveBodylessCalleesIncludesEmittedInlineOnlyInWideMode() {
        let interner = StringInterner()
        let types = TypeSystem()
        let emitted = SymbolID(rawValue: 20)
        let emittedDecl = makeInlineFixtureFunction(
            "emittedRecursive", symbol: emitted.rawValue, interner: interner, types: types,
            body: [makeInlineFixtureCall(to: emitted, callee: "emittedRecursive", interner: interner)],
            isInline: true, isInlineOnly: false
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([emittedDecl]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        // The default diagnostic graph contains only bodyless functions, so an
        // emitted inline body is absent even when it is recursive. The wide
        // graph used when retaining recursive emitted bodies includes it.
        #expect(index.recursiveBodylessCallees().isEmpty)
        #expect(index.recursiveBodylessCallees(includingEmittedInlineFunctions: true) == [emitted])
    }

    @Test
    func testRecursiveBodylessCalleesIsEmptyWhenAcyclic() {
        let interner = StringInterner()
        let types = TypeSystem()
        let ids = (10 ... 44).map { SymbolID(rawValue: Int32($0)) }
        let chain = ids.prefix(32).enumerated().map { offset, symbol in
            makeInlineFixtureFunction("chain\(offset)", symbol: symbol.rawValue, interner: interner, types: types,
                         body: [makeInlineFixtureCall(to: offset == 0 ? nil : ids[offset - 1],
                                     callee: offset == 0 ? "$reifiedEnumValues" : "chain\(offset - 1)", interner: interner)],
                         isInline: true, isInlineOnly: offset == 0)
        }
        let bodylessOnly = makeInlineFixtureFunction("bodylessOnly", symbol: ids[32].rawValue, interner: interner, types: types, isInline: true, isInlineOnly: true)
        let unrelated = makeInlineFixtureFunction("unrelated", symbol: ids[33].rawValue, interner: interner, types: types,
                                     body: [makeInlineFixtureCall(to: ids[32], callee: "bodylessOnly", interner: interner),
                                            makeInlineFixtureCall(to: nil, callee: "chain31", interner: interner)], isInline: true)
        let plain = makeInlineFixtureFunction("plain", symbol: ids[34].rawValue, interner: interner, types: types,
                                 body: [makeInlineFixtureCall(to: ids[0], callee: "chain0", interner: interner)])
        let index = InlineExpansionIndex(module: makeInlineFixtureModule(Array(chain.reversed()) + [bodylessOnly, unrelated, plain]),
                                         importedInlineFunctions: ImportedInlineFunctionStore(), reifiedEnumValuesCallee: interner.intern("$reifiedEnumValues"))
        #expect(index.bodylessInlineSymbols == Set(ids.prefix(33)))
        #expect(index.recursiveBodylessCallees().isEmpty)
    }

    @Test
    func testRecursiveBodylessCalleesTracksTheCurrentSnapshot() {
        let interner = StringInterner()
        let types = TypeSystem()
        let selfCall = SymbolID(rawValue: 10)
        let recursive = makeInlineFixtureFunction(
            "selfCall", symbol: selfCall.rawValue, interner: interner, types: types,
            body: [makeInlineFixtureCall(to: selfCall, callee: "selfCall", interner: interner)],
            isInline: true, isInlineOnly: true
        )
        let index = InlineExpansionIndex(
            module: makeInlineFixtureModule([recursive]),
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        #expect(index.recursiveBodylessCallees() == [selfCall])

        // Once a recorded expansion removes the self-call edge, the callee
        // is no longer recursive.
        var expanded = recursive
        expanded.replaceBody([.returnUnit], locations: [nil])
        index.recordExpansion(of: recursive.symbol, to: expanded)
        #expect(index.recursiveBodylessCallees().isEmpty)
    }
}
#endif
