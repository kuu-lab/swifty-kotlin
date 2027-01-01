@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension SemaCacheContextTests {

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaCleanDifferentialVerificationAndStats() throws {


        let sources: [String] = [
            // testDifferentialVerificationUnresolvedFunction
            """
            package sample0

                    fun main() {
                        val x = unknown(42)
                    }

            """,
            // testDifferentialVerificationClassAndMemberCall
            """
            package sample1

                    class Foo {
                        fun bar(): Int = 42
                    }
                    fun main() {
                        val f = Foo()
                        val x = f.bar()
                    }

            """,
            // testDifferentialVerificationBinaryOperator
            """
            package sample2

                    fun main() {
                        val a = 1 + 2
                        val b = "hello" + " world"
                        val c = a > 0
                    }

            """,
            // testDifferentialVerificationMultipleOverloads
            """
            package sample3

                    fun greet(name: String): String = "Hello, " + name
                    fun greet(count: Int): String = "Hello #" + count.toString()
                    fun main() {
                        val a = greet("world")
                        val b = greet(42)
                    }

            """,
            // testDiagnosticSourceRangesCorrectWithCache
            """
            package sample4

                    fun main() {
                        val x = unknownFn(1)
                        val y = unknownFn(1)
                    }

            """,
            // testDifferentialVerificationInheritance
            """
            package sample5

                    open class Animal {
                        open fun speak(): String = "..."
                    }
                    class Dog : Animal() {
                        override fun speak(): String = "Woof"
                    }
                    fun main() {
                        val d: Animal = Dog()
                        val s = d.speak()
                    }

            """,
            // testDifferentialVerificationCallableReference
            """
            package sample6

                    fun double(x: Int): Int = x * 2
                    fun main() {
                        val fn = ::double
                    }

            """,
            // testScopeCacheStatisticsAreTracked
            """
            package sample7
            fun noop() {}
            """,
            // testDifferentialVerificationLambda
            """
            package sample8

                    fun apply(f: (Int) -> Int, x: Int): Int = f(x)
                    fun main() {
                        val result = apply({ it * 2 }, 5)
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let cachedCtx = makeCompilationContext(inputs: paths, frontendFlags: ["sema-cache"], includeStdlib: true)
            try runSema(cachedCtx)

            // === testDifferentialVerificationUnresolvedFunction ===

            do {
                let sample0Path = paths[0]
                let diagsNoCache = diagnosticsForPath(sample0Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample0Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for unresolved function with and without cache"
                )
            }

            // === testDifferentialVerificationClassAndMemberCall ===

            do {
                let sample1Path = paths[1]
                let diagsNoCache = diagnosticsForPath(sample1Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample1Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for class member calls with and without cache"
                )
            }

            // === testDifferentialVerificationBinaryOperator ===

            do {
                let sample2Path = paths[2]
                let diagsNoCache = diagnosticsForPath(sample2Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample2Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for binary operators with and without cache"
                )
            }

            // === testDifferentialVerificationMultipleOverloads ===

            do {
                let sample3Path = paths[3]
                let diagsNoCache = diagnosticsForPath(sample3Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample3Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for overloaded functions with and without cache"
                )
            }

            // === testDiagnosticSourceRangesCorrectWithCache ===

            do {
                let sample4Path = paths[4]

                // Two identical failing calls at different lines must produce diagnostics
                // that point to their respective (different) source locations.
                let diags = diagnosticsForPath(sample4Path, in: cachedCtx)

                // There should be at least two diagnostics for the two unresolved calls
                let unresolvedDiags = diags.filter { $0.code == "KSWIFTK-SEMA-0023" }
                #expect(
                    unresolvedDiags.count >= 2,
                    "Should have at least 2 unresolved function diagnostics"
                )
                if unresolvedDiags.count >= 2 {
                    // The two diagnostics must have different source ranges (different lines)
                    let ranges = unresolvedDiags.compactMap(\.primaryRange)
                    #expect(ranges.count == unresolvedDiags.count, "All diagnostics should have a primaryRange")
                    if ranges.count >= 2 {
                        #expect(
                            ranges[0] != ranges[1],
                            "Two identical failing calls at different locations must produce diagnostics with different source ranges"
                        )
                    }
                }
            }

            // === testDifferentialVerificationInheritance ===

            do {
                let sample5Path = paths[5]
                let diagsNoCache = diagnosticsForPath(sample5Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample5Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for inheritance with and without cache"
                )
            }

            // === testDifferentialVerificationCallableReference ===

            do {
                let sample6Path = paths[6]
                let diagsNoCache = diagnosticsForPath(sample6Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample6Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for callable references with and without cache"
                )
            }

            // === testScopeCacheStatisticsAreTracked ===

            do {
                let setup = makeSemaModule()
                let interner = setup.interner
                let symbols = setup.symbols

                let fooName = interner.intern("foo")
                let sym = symbols.define(
                    kind: .function, name: fooName,
                    fqName: [interner.intern("test"), interner.intern("foo")],
                    declSite: nil, visibility: .public, flags: []
                )

                let scope = BaseScope(parent: nil, symbols: symbols)
                scope.insert(sym)

                let cache = SemaCacheContext()

                #expect(cache.scopeHits == 0)
                #expect(cache.scopeMisses == 0)

                // First lookup: cache miss
                _ = cache.lookupInScope(fooName, scope: scope)
                #expect(cache.scopeHits == 0, "First lookup should be a miss")
                #expect(cache.scopeMisses == 1, "First lookup should be a miss")

                // Second lookup: cache hit
                _ = cache.lookupInScope(fooName, scope: scope)
                #expect(cache.scopeHits == 1, "Second lookup should be a hit")
                #expect(cache.scopeMisses == 1, "Miss count should not change")

                // Third lookup (different name): cache miss
                let barName = interner.intern("bar")
                _ = cache.lookupInScope(barName, scope: scope)
                #expect(cache.scopeHits == 1, "Unknown name should be a miss")
                #expect(cache.scopeMisses == 2, "Miss count should increment")
            }

            // === testDifferentialVerificationLambda ===

            do {
                let sample8Path = paths[8]
                let diagsNoCache = diagnosticsForPath(sample8Path, in: ctx)
                let diagsCached = diagnosticsForPath(sample8Path, in: cachedCtx)

                #expect(
                    diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
                    "Diagnostics must match for lambda expressions with and without cache"
                )
            }

        }
    }

}

@Suite
struct SemaCacheContextTests {
    // MARK: - Scope Lookup Cache

    @Test func testScopeLookupCacheReturnsSameResultAsUncached() {
        let setup = makeSemaModule()
        let interner = setup.interner
        let symbols = setup.symbols

        let fooName = interner.intern("foo")
        let sym = symbols.define(
            kind: .function, name: fooName,
            fqName: [interner.intern("test"), interner.intern("foo")],
            declSite: nil, visibility: .public, flags: []
        )

        let scope = BaseScope(parent: nil, symbols: symbols)
        scope.insert(sym)

        let cache = SemaCacheContext()
        let uncachedResult = scope.lookup(fooName)
        let cachedResult = cache.lookupInScope(fooName, scope: scope)

        #expect(uncachedResult == cachedResult, "Cached scope lookup must return the same result as uncached")

        // Second call should return the same result (from cache)
        let cachedResult2 = cache.lookupInScope(fooName, scope: scope)
        #expect(cachedResult == cachedResult2, "Repeated cached lookup must be stable")
    }

    @Test func testScopeLookupCacheReturnsEmptyForUnknownName() {
        let setup = makeSemaModule()
        let interner = setup.interner

        let scope = BaseScope(parent: nil, symbols: setup.symbols)
        let cache = SemaCacheContext()

        let result = cache.lookupInScope(interner.intern("nonexistent"), scope: scope)
        #expect(result.isEmpty)
    }

    @Test func cachedLookupTracksParentInsertionsAndLocalShadowing() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let name = setup.interner.intern("foo")
        let parent = BaseScope(parent: nil, symbols: symbols)
        let child = BlockScope(parent: parent, symbols: symbols)
        let cache = SemaCacheContext()
        func define() -> SymbolID {
            symbols.define(kind: .function, name: name, fqName: [name],
                           declSite: nil, visibility: .public, flags: [])
        }

        #expect(cache.lookupInScope(name, scope: child).isEmpty)
        let outer = define()
        parent.insert(outer)
        #expect(cache.lookupInScope(name, scope: child) == [outer])
        let inner = define()
        child.insert(inner)
        #expect(cache.lookupInScope(name, scope: child) == [inner])
        let overload = define()
        child.insert(overload)
        #expect(cache.lookupInScope(name, scope: child) == [inner, overload])

        let alias = setup.interner.intern("alias")
        #expect(cache.lookupInScope(alias, scope: child).isEmpty)
        child.insertWithAlias(inner, asName: alias)
        #expect(cache.lookupInScope(alias, scope: child) == [inner])
        let hits = cache.scopeHits
        #expect(cache.lookupInScope(alias, scope: child) == [inner])
        #expect(cache.scopeHits == hits + 1)
    }

    @Test func cachedLookupDoesNotHideDeferredPackageChanges() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let package = setup.interner.intern("pkg")
        let name = setup.interner.intern("late")
        let scope = PackageMembersScope(
            parent: nil, symbols: symbols, packages: [([package], { _ in true })]
        )
        let file = FileScope(parent: scope, symbols: symbols)
        let cache = SemaCacheContext()
        #expect(cache.lookupInScope(name, scope: file).isEmpty)

        let late = symbols.define(
            kind: .function, name: name, fqName: [package, name],
            declSite: nil, visibility: .public, flags: []
        )
        #expect(cache.lookupInScope(name, scope: file) == [late])
        #expect(cache.lookupInScope(name, scope: file) == file.lookup(name))

        let extraPackage = setup.interner.intern("extra")
        let extra = symbols.define(
            kind: .function, name: name, fqName: [extraPackage, name],
            declSite: nil, visibility: .public, flags: []
        )
        scope.addPackage([extraPackage], include: { _ in true })
        #expect(cache.lookupInScope(name, scope: file) == [late, extra])
    }

    @Test func packageMemoRevalidatesPreciseNamesAndAncestorVisibility() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let interner = setup.interner
        let ownerName = interner.intern("Owner")
        let name = interner.intern("member")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName],
                                   declSite: nil, visibility: .public)
        let member = symbols.define(kind: .function, name: name, fqName: [ownerName, name],
                                    declSite: nil, visibility: .public)
        symbols.setParentSymbol(owner, for: member)
        var reads = 0
        let paths = (0..<8).map { [interner.intern("package\($0)")] }
        var packages: [(path: [InternedString], include: (SymbolID) -> Bool)] =
            paths.map { ($0, { _ in true }) }
        packages.append(([ownerName], { id in
            symbols.symbol(id)?.visibility == .public && symbols.symbol(owner)?.visibility == .public
        }))
        let scope = PackageMembersScope(parent: nil, symbols: symbols, packages: packages) { _ in
            reads += 1
            return []
        }
        #expect(scope.lookup(name) == [member])
        #expect(reads == 1)
        for _ in 0..<6 { #expect(scope.lookup(name) == [member]) }
        #expect(reads == 1)
        let unrelated = interner.intern("unrelated")
        _ = symbols.define(kind: .function, name: unrelated, fqName: [unrelated],
                           declSite: nil, visibility: .public)
        for _ in 0..<6 { #expect(scope.lookup(name) == [member]) }
        #expect(reads == 1, "Unrelated mutations must not invalidate this vector")
        symbols.setVisibility(.private, for: owner)
        #expect(scope.lookup(name).isEmpty)
        #expect(reads == 2, "An ancestor mutation invalidates its descendant binding")
        symbols.setVisibility(.public, for: owner)
        #expect(scope.lookup(name) == [member])
        #expect(reads == 3)
        let imported = symbols.define(kind: .function, name: name, fqName: paths[0] + [name],
                                      declSite: nil, visibility: .public)
        #expect(scope.lookup(name) == [imported, member])
        #expect(reads == 4)
        symbols.setVisibility(.private, for: member)
        #expect(scope.lookup(name) == [imported])
        #expect(reads == 5)
    }

    @Test func packageMemoDoesNotStampBindingThatChangedDuringItsWalk() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let interner = setup.interner
        let a = interner.intern("a")
        let b = interner.intern("b")
        let name = interner.intern("member")
        let early = symbols.define(kind: .function, name: name, fqName: [a, name],
                                   declSite: nil, visibility: .public)
        let late = symbols.define(kind: .function, name: name, fqName: [b, name],
                                  declSite: nil, visibility: .public)
        var didMutate = false
        var reads = 0
        let scope = PackageMembersScope(parent: nil, symbols: symbols, packages: [
            ([a], { symbols.symbol($0)?.visibility == .public }),
            ([b], { _ in
                if !didMutate {
                    didMutate = true
                    symbols.setVisibility(.private, for: early)
                }
                return true
            }),
        ]) { _ in reads += 1; return [] }
        #expect(scope.lookup(name) == [early, late])
        #expect(scope.lookup(name) == [late])
        #expect(scope.lookup(name) == [late])
        #expect(reads == 2)
    }

    @Test func packageMemoFirstReadFollowsSourceCandidatesAndWorkerChanges() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let interner = setup.interner
        let package = interner.intern("pkg")
        let name = interner.intern("member")
        let other = interner.intern("other")
        let extra = symbols.define(kind: .function, name: other, fqName: [other],
                                   declSite: nil, visibility: .public)
        var inserted: SymbolID?
        var sourceReads = 0
        let scope = PackageMembersScope(
            parent: nil, symbols: symbols, packages: [([package], { _ in true })]
        ) { _ in
            sourceReads += 1
            if let inserted { return [inserted, extra] }
            let new = symbols.define(kind: .function, name: name, fqName: [package, name],
                                     declSite: nil, visibility: .public)
            inserted = new
            return [new, extra]
        }
        let first = scope.lookup(name)
        #expect(first.count == 2)
        #expect(first.last == extra)
        #expect(scope.lookup(name) == first)
        #expect(sourceReads == 1)
        // The worker owns its own symbol table and local mutation version.
        let worker = symbols.makeSemaWorkerSymbols()
        let workerScope = PackageMembersScope(
            parent: nil, symbols: worker, packages: [([package], { _ in true })]
        )
        #expect(workerScope.lookup(name) == Array(first.prefix(1)))
        let originalOnly = symbols.define(kind: .function, name: name, fqName: [package, name],
                                             declSite: nil, visibility: .public)
        #expect(scope.lookup(name) == first + [originalOnly])
        #expect(workerScope.lookup(name) == Array(first.prefix(1)))
        let workerOnly = worker.define(kind: .function, name: name, fqName: [package, name],
                                       declSite: nil, visibility: .public)
        #expect(workerScope.lookup(name) == Array(first.prefix(1)) + [workerOnly])
        #expect(scope.lookup(name) == first + [originalOnly])
        #expect(sourceReads == 2)
    }

    @Test func packageMemoUnrelatedMutationDuringWalkKeepsPreciselyValidResult() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let interner = setup.interner
        let a = interner.intern("a")
        let b = interner.intern("b")
        let name = interner.intern("member")
        let unrelated = interner.intern("unrelated")
        let early = symbols.define(kind: .function, name: name, fqName: [a, name],
                                   declSite: nil, visibility: .public)
        let late = symbols.define(kind: .function, name: name, fqName: [b, name],
                                  declSite: nil, visibility: .public)
        var didMutate = false
        var sourceReads = 0
        let scope = PackageMembersScope(parent: nil, symbols: symbols, packages: [
            ([a], { _ in true }),
            ([b], { _ in
                if !didMutate {
                    didMutate = true
                    _ = symbols.define(kind: .function, name: unrelated, fqName: [unrelated],
                                       declSite: nil, visibility: .public)
                }
                return true
            }),
        ]) { _ in sourceReads += 1; return [] }
        #expect(scope.lookup(name) == [early, late])
        #expect(scope.lookup(name) == [early, late])
        #expect(sourceReads == 1)
    }

    // MARK: - Symbol Lookup Cache

    @Test func testSymbolLookupCacheReturnsSameResultAsUncached() {
        let setup = makeSemaModule()
        let interner = setup.interner
        let symbols = setup.symbols

        let sym = symbols.define(
            kind: .function, name: interner.intern("fn"),
            fqName: [interner.intern("test"), interner.intern("fn")],
            declSite: nil, visibility: .public, flags: []
        )

        let cache = SemaCacheContext()
        let uncached = symbols.symbol(sym)
        let cached = cache.symbol(sym, in: symbols)

        #expect(uncached?.id == cached?.id)
        #expect(uncached?.kind == cached?.kind)

        // Second call
        let cached2 = cache.symbol(sym, in: symbols)
        #expect(cached?.id == cached2?.id)
    }

    @Test func testSymbolLookupCacheReturnsNilForInvalidID() {
        let setup = makeSemaModule()
        let cache = SemaCacheContext()

        let invalidID = SymbolID(rawValue: 9999)
        let result = cache.symbol(invalidID, in: setup.symbols)
        #expect(result == nil)

        // Repeated lookup still returns nil
        let result2 = cache.symbol(invalidID, in: setup.symbols)
        #expect(result2 == nil)
    }

    @Test func symbolLookupReadsLiveRecordAndLateDefinition() throws {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let name = setup.interner.intern("fn")
        let symbol = symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: nil, visibility: .public, flags: []
        )
        let cache = SemaCacheContext()
        #expect(cache.symbol(symbol, in: symbols)?.visibility == .public)
        symbols.insertFlags(.inlineFunction, for: symbol)
        symbols.setVisibility(.private, for: symbol)
        let location = SourceLocation(file: FileID(rawValue: 1), offset: 0)
        let site = SourceRange(start: location, end: location)
        symbols.setDeclSite(site, for: symbol)
        #expect(cache.symbol(symbol, in: symbols)?.flags.contains(.inlineFunction) == true)
        #expect(cache.symbol(symbol, in: symbols)?.visibility == .private)
        #expect(cache.symbol(symbol, in: symbols)?.declSite == site)

        let future = SymbolID(rawValue: Int32(symbols.count))
        #expect(cache.symbol(future, in: symbols) == nil)
        let laterName = setup.interner.intern("later")
        let later = symbols.define(
            kind: .function, name: laterName, fqName: [laterName],
            declSite: nil, visibility: .public, flags: []
        )
        #expect(later == future)
        #expect(cache.symbol(future, in: symbols)?.name == laterName)

        let otherTable = SymbolTable()
        let first = otherTable.define(
            kind: .function, name: laterName, fqName: [laterName],
            declSite: nil, visibility: .public, flags: []
        )
        // Populate the same raw ID from the original table before reading the other.
        let sameID = try #require(symbols.symbol(first))
        _ = cache.symbol(sameID.id, in: symbols)
        #expect(cache.symbol(first, in: otherTable)?.name == laterName)
    }

    // MARK: - Call Resolution Cache

    @Test func testCallResolutionCacheReturnsSameResultAsUncached() {
        let setup = makeSemaModule()
        let interner = setup.interner
        let symbols = setup.symbols
        let types = setup.types

        let intType = types.make(.primitive(.int, .nonNull))

        let fn = symbols.define(
            kind: .function, name: interner.intern("add"),
            fqName: [interner.intern("test"), interner.intern("add")],
            declSite: nil, visibility: .public, flags: []
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: intType),
            for: fn
        )

        let call = CallExpr(
            range: makeRange(start: 0, end: 10),
            calleeName: interner.intern("add"),
            args: [CallArg(type: intType)]
        )

        // Resolve without cache
        let resolverNoCache = OverloadResolver()
        let uncached = resolverNoCache.resolveCall(
            candidates: [fn], call: call, expectedType: intType, ctx: setup.ctx
        )

        // Resolve with cache
        let resolverWithCache = OverloadResolver()
        let cache = SemaCacheContext()
        resolverWithCache.cacheContext = cache
        let cached = resolverWithCache.resolveCall(
            candidates: [fn], call: call, expectedType: intType, ctx: setup.ctx
        )

        // Verify identical results
        #expect(uncached.chosenCallee == cached.chosenCallee)
        #expect(uncached.substitutedTypeArguments == cached.substitutedTypeArguments)
        #expect(uncached.parameterMapping == cached.parameterMapping)
        #expect(uncached.diagnostic == cached.diagnostic)

        // Second call should be a cache hit
        let cached2 = resolverWithCache.resolveCall(
            candidates: [fn], call: call, expectedType: intType, ctx: setup.ctx
        )
        #expect(cached.chosenCallee == cached2.chosenCallee)
        #expect(cached.parameterMapping == cached2.parameterMapping)
        #expect(cache.callResolutionHits == 1, "Second call should be a cache hit")
        #expect(cache.callResolutionMisses == 1, "First call should be a cache miss")
    }

    @Test func callResolutionCacheTracksPriorityAnnotationChanges() {
        let setup = makeSemaModule()
        let name = setup.interner.intern("choose")
        let signature = FunctionSignature(parameterTypes: [setup.types.intType], returnType: setup.types.intType)
        let candidates = ["a", "b"].map { suffix in
            let symbol = setup.symbols.define(
                kind: .function, name: name, fqName: [setup.interner.intern(suffix), name],
                declSite: nil, visibility: .public, flags: []
            )
            setup.symbols.setFunctionSignature(signature, for: symbol)
            return symbol
        }
        let low = [MetadataAnnotationRecord(
            annotationFQName: KnownCompilerAnnotation.lowPriorityInOverloadResolution.qualifiedName
        )]
        setup.symbols.setAnnotations(low, for: candidates[1])
        let call = CallExpr(range: makeRange(), calleeName: name, args: [CallArg(type: setup.types.intType)])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        #expect(resolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == candidates[0])
        setup.symbols.setAnnotations([], for: candidates[1])
        setup.symbols.setAnnotations(low, for: candidates[0])
        let expected = OverloadResolver().resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: setup.ctx)
        #expect(expected.chosenCallee == candidates[1])
        #expect(resolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == expected.chosenCallee)
        #expect(resolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == expected.chosenCallee)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 1)
    }

    @Test func callResolutionCacheTracksDefaultOwnerSignatureChanges() {
        let setup = makeSemaModule()
        let name = setup.interner.intern("defaults")
        let signature = FunctionSignature(parameterTypes: [setup.types.intType], returnType: setup.types.intType)
        let owner = setup.symbols.define(
            kind: .function, name: name, fqName: [setup.interner.intern("expect"), name],
            declSite: nil, visibility: .public, flags: []
        )
        let actual = setup.symbols.define(
            kind: .function, name: name, fqName: [setup.interner.intern("actual"), name],
            declSite: nil, visibility: .public, flags: []
        )
        setup.symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [setup.types.intType], returnType: setup.types.intType,
            valueParameterHasDefaultValues: [true]
        ), for: owner)
        setup.symbols.setFunctionSignature(signature, for: actual)
        setup.symbols.setExpectActualLink(expect: owner, actual: actual)
        let call = CallExpr(range: makeRange(), calleeName: name, args: [])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        #expect(resolver.resolveCall(candidates: [actual], call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == actual)
        setup.symbols.setFunctionSignature(signature, for: owner)
        let expected = OverloadResolver().resolveCall(candidates: [actual], call: call, expectedType: nil, ctx: setup.ctx)
        #expect(expected.chosenCallee == nil)
        let observed = resolver.resolveCall(candidates: [actual], call: call, expectedType: nil, ctx: setup.ctx)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 0)
    }

    @Test func callResolutionCacheTracksNominalHierarchyChanges() {
        let setup = makeSemaModule()
        setup.types.symbolTable = setup.symbols
        func nominal(_ spelling: String) -> SymbolID {
            let name = setup.interner.intern(spelling)
            return setup.symbols.define(
                kind: .class, name: name, fqName: [name],
                declSite: nil, visibility: .public, flags: []
            )
        }
        let parent = nominal("Parent"), child = nominal("Child")
        let parentType = setup.types.make(.classType(ClassType(classSymbol: parent)))
        let childType = setup.types.make(.classType(ClassType(classSymbol: child)))
        setup.types.setNominalDirectSupertypes([parent], for: child)
        setup.symbols.setDirectSupertypes([parent], for: child)
        let name = setup.interner.intern("accept")
        let fn = setup.symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public, flags: []
        )
        setup.symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [parentType], returnType: setup.types.intType
        ), for: fn)
        let call = CallExpr(range: makeRange(), calleeName: name, args: [CallArg(type: childType)])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == fn)
        setup.types.setNominalDirectSupertypes([], for: child)
        setup.symbols.setDirectSupertypes([], for: child)
        let expected = OverloadResolver().resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx)
        #expect(expected.chosenCallee == nil)
        let observed = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 0)
    }

    @Test func callResolutionCacheTracksGenericMetadataChanges() {
        let setup = makeSemaModule()
        let types = setup.types, symbols = setup.symbols
        types.symbolTable = symbols
        func symbol(_ spelling: String, kind: SymbolKind) -> SymbolID {
            let name = setup.interner.intern(spelling)
            return symbols.define(
                kind: kind, name: name, fqName: [name],
                declSite: nil, visibility: .public, flags: []
            )
        }

        // Each formerly successful lookup should hit when metadata is unchanged,
        // then miss after the mutation, reproducing the uncached rejection.
        func check(
            _ spelling: String, parameter: TypeID, argument: TypeID,
            generic: [SymbolID] = [], initial: () -> Void, mutate: () -> Void
        ) {
            let fn = symbol(spelling, kind: .function)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [parameter], returnType: types.intType,
                typeParameterSymbols: generic
            ), for: fn)
            let call = CallExpr(range: makeRange(), calleeName: setup.interner.intern(spelling),
                                args: [CallArg(type: argument)])
            let resolver = OverloadResolver()
            let cache = SemaCacheContext()
            resolver.cacheContext = cache
            initial()
            #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == fn)
            initial()
            #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx).chosenCallee == fn)
            #expect(cache.callResolutionHits == 1)
            mutate()
            let expected = OverloadResolver().resolveCall(
                candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx
            )
            let observed = resolver.resolveCall(
                candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx
            )
            #expect(expected.chosenCallee == nil)
            #expect(observed.chosenCallee == expected.chosenCallee)
            #expect(observed.diagnostic == expected.diagnostic)
            #expect(observed.substitutedTypeArguments == expected.substitutedTypeArguments)
            #expect(cache.callResolutionMisses == 2)
            #expect(cache.callResolutionHits == 1)
        }

        let parent = symbol("Parent", kind: .class), child = symbol("Child", kind: .class)
        let parentType = types.make(.classType(ClassType(classSymbol: parent)))
        let childType = types.make(.classType(ClassType(classSymbol: child)))
        types.setNominalDirectSupertypes([parent], for: child)
        let box = symbol("Box", kind: .class), t = symbol("T", kind: .typeParameter)
        types.setNominalTypeParameterSymbols([t], for: box)
        let boxParent = types.make(.classType(ClassType(classSymbol: box, args: [.invariant(parentType)])))
        let boxChild = types.make(.classType(ClassType(classSymbol: box, args: [.invariant(childType)])))
        check("variance", parameter: boxParent, argument: boxChild, initial: {
            types.setNominalTypeParameterVariances([.out], for: box)
        }, mutate: {
            types.setNominalTypeParameterVariances([.invariant], for: box)
        })

        let genericT = symbol("GenericT", kind: .typeParameter)
        let genericType = types.make(.typeParam(TypeParamType(symbol: genericT)))
        check("symbolBounds", parameter: genericType, argument: childType, generic: [genericT], initial: {
            symbols.setTypeParameterUpperBounds([parentType], for: genericT)
        }, mutate: {
            symbols.setTypeParameterUpperBounds([types.intType], for: genericT)
        })

        let subclass = symbol("Subclass", kind: .class)
        let subtype = types.make(.classType(ClassType(classSymbol: subclass)))
        types.setNominalDirectSupertypes([box], for: subclass)
        check("supertypeArgs", parameter: boxParent, argument: subtype, initial: {
            types.setNominalSupertypeTypeArgs([.invariant(parentType)], for: subclass, supertype: box)
        }, mutate: {
            types.setNominalSupertypeTypeArgs([.invariant(childType)], for: subclass, supertype: box)
        })

        types.setNominalTypeParameterVariances([.out], for: box)
        let boxStar = types.make(.classType(ClassType(classSymbol: box, args: [.star])))
        check("nominalBounds", parameter: boxParent, argument: boxStar, initial: {
            types.setNominalTypeParameterUpperBounds([[parentType]], for: box)
        }, mutate: {
            types.setNominalTypeParameterUpperBounds([[types.intType]], for: box)
        })

        types.setNominalTypeParameterUpperBounds([[]], for: box)
        let t2 = symbol("T2", kind: .typeParameter)
        symbols.setTypeParameterUpperBounds([parentType], for: t)
        symbols.setTypeParameterUpperBounds([types.intType], for: t2)
        check("parameterSymbols", parameter: boxParent, argument: boxStar, initial: {
            types.setNominalTypeParameterSymbols([t], for: box)
        }, mutate: {
            types.setNominalTypeParameterSymbols([t2], for: box)
        })
    }

    @Test func callResolutionCacheTracksCallSiteAndCandidateContext() {
        let setup = makeSemaModule()
        let ctx = setup.ctx, types = setup.types, symbols = setup.symbols
        types.symbolTable = symbols
        func symbol(_ name: String, kind: SymbolKind, owner: String? = nil) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(
                kind: kind, name: interned, fqName: owner.map { [setup.interner.intern($0), interned] } ?? [interned],
                declSite: nil, visibility: .public, flags: []
            )
        }
        func range(_ file: Int32, offset: Int = 0) -> SourceRange {
            SourceRange(
                start: SourceLocation(file: FileID(rawValue: file), offset: offset),
                end: SourceLocation(file: FileID(rawValue: file), offset: offset + 1)
            )
        }
        func call(_ name: String, _ args: [CallArg], file: Int32 = 1, offset: Int = 0) -> CallExpr {
            CallExpr(range: range(file, offset: offset), calleeName: setup.interner.intern(name), args: args)
        }
        func check(
            _ fn: SymbolID, initial: CallExpr, changed: CallExpr, receiver: TypeID? = nil,
            expectedMapping: [Int: Int]? = nil, mutate: () -> Void = {}
        ) {
            let resolver = OverloadResolver()
            let cache = SemaCacheContext()
            resolver.cacheContext = cache
            func resolve(_ resolver: OverloadResolver, _ call: CallExpr) -> ResolvedCall {
                resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, implicitReceiverType: receiver, ctx: ctx)
            }
            #expect(resolve(resolver, initial).chosenCallee == fn)
            #expect(resolve(resolver, initial).chosenCallee == fn)
            #expect(cache.callResolutionHits == 1)
            mutate()
            let expected = resolve(OverloadResolver(), changed)
            let observed = resolve(resolver, changed)
            if let expectedMapping {
                #expect(expected.chosenCallee == fn)
                #expect(expected.parameterMapping == expectedMapping)
            } else {
                #expect(expected.chosenCallee == nil)
            }
            #expect(observed.chosenCallee == expected.chosenCallee)
            #expect(observed.parameterMapping == expected.parameterMapping)
            #expect(observed.substitutedTypeArguments == expected.substitutedTypeArguments)
            #expect(observed.diagnostic == expected.diagnostic)
            #expect(cache.callResolutionMisses == 2)
            #expect(cache.callResolutionHits == 1)
        }

        // Bound errors can be omitted in imported JVM stub files or suppressed
        // in a source range. Neither successful recovery applies elsewhere.
        let f = symbol("f", kind: .function), t = symbol("T", kind: .typeParameter)
        let tt = types.make(.typeParam(TypeParamType(symbol: t)))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [tt], returnType: tt, typeParameterSymbols: [t]
        ), for: f)
        symbols.setTypeParameterUpperBounds([types.stringType], for: t)
        ctx.jvmClasspathStubFiles = [FileID(rawValue: 0)]
        check(f, initial: call("f", [CallArg(type: types.intType)], file: 0),
              changed: call("f", [CallArg(type: types.intType)]))
        ctx.diagnostics.addSuppression(code: "UPPER_BOUND_VIOLATED_IN_TYPE_OPERATOR_OR_PARAMETER_BOUNDS_ERROR", range: range(1))
        check(f, initial: call("f", [CallArg(type: types.intType)]),
              changed: call("f", [CallArg(type: types.intType)], offset: 20))

        let g = symbol("g", kind: .function)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.intType, types.intType], returnType: types.intType,
            valueParameterHasDefaultValues: [true, true]
        ), for: g)
        check(g, initial: call("g", [CallArg(type: types.intType, bindsToLastParameter: true)]),
              changed: call("g", [CallArg(type: types.intType)]), expectedMapping: [0: 0])

        let h = symbol("h", kind: .function), ht = symbol("HT", kind: .typeParameter)
        let htt = types.make(.typeParam(TypeParamType(symbol: ht)))
        let parent = symbol("Parent", kind: .class), left = symbol("Left", kind: .class)
        let right = symbol("Right", kind: .class)
        types.setNominalDirectSupertypes([parent], for: left)
        types.setNominalDirectSupertypes([parent], for: right)
        let lt = types.make(.classType(ClassType(classSymbol: left)))
        let rt = types.make(.classType(ClassType(classSymbol: right)))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [htt, htt], returnType: htt, typeParameterSymbols: [ht]
        ), for: h)
        let hc = call("h", [CallArg(type: lt), CallArg(type: rt)])
        check(h, initial: hc, changed: hc) {
            symbols.setAnnotations([MetadataAnnotationRecord(
                annotationFQName: KnownCompilerAnnotation.onlyInputTypes.qualifiedName
            )], for: ht)
        }

        let k = symbol("k", kind: .function), kp = symbol("kp", kind: .valueParameter)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.uintType], returnType: types.intType,
            valueParameterSymbols: [kp]
        ), for: k)
        let coercion = [MetadataAnnotationRecord(
            annotationFQName: KnownCompilerAnnotation.implicitIntegerCoercion.qualifiedName
        )]
        ctx.implicitSignedToUnsignedIntegerConversionEnabled = true
        symbols.setAnnotations(coercion, for: kp)
        let kc = call("k", [CallArg(type: types.intType, signedIntegerLiteral: 1)])
        check(k, initial: kc, changed: kc) { symbols.setAnnotations([], for: kp) }
        symbols.setAnnotations(coercion, for: kp)
        check(k, initial: kc, changed: kc) { ctx.implicitSignedToUnsignedIntegerConversionEnabled = false }

        let box = symbol("Box", kind: .class), bt = symbol("BT", kind: .typeParameter)
        let btt = types.make(.typeParam(TypeParamType(symbol: bt)))
        types.setNominalTypeParameterSymbols([bt], for: box)
        types.setNominalTypeParameterVariances([.invariant], for: box)
        let boxInt = types.make(.classType(ClassType(classSymbol: box, args: [.invariant(types.intType)])))
        let member = symbol("accept", kind: .function, owner: "Box")
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [btt], returnType: types.intType,
            typeParameterSymbols: [bt], classTypeParameterCount: 1
        ), for: member)
        let mc = call("accept", [CallArg(type: types.stringType)])
        check(member, initial: mc, changed: mc, receiver: boxInt) {
            symbols.setParentSymbol(box, for: member)
        }

        let lambdaFn = symbol("lambda", kind: .function)
        let plain = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let receiverFn = types.make(.functionType(FunctionType(
            receiver: types.stringType, params: [], returnType: types.intType
        )))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [receiverFn], returnType: types.intType
        ), for: lambdaFn)
        check(lambdaFn, initial: call("lambda", [CallArg(type: plain, isLambdaLiteral: true)]),
              changed: call("lambda", [CallArg(type: plain)]))
    }

    @Test func callResolutionCacheTracksWorkerReadIsolation() {
        let setup = makeSemaModule()
        let symbols = setup.symbols
        let name = setup.interner.intern("SharedBeforeFork")
        let id = symbols.define(kind: .class, name: name, fqName: [name],
                                declSite: nil, visibility: .public, flags: [])
        let (worker, parentReads) = symbols.collectOverloadReads {
            #expect(symbols.isRecordingOverloadReads)
            _ = symbols.symbol(id)
            let worker = symbols.makeSemaWorkerSymbols()
            #expect(worker !== symbols)
            #expect(!worker.isRecordingOverloadReads)
            let (_, workerReads) = worker.collectOverloadReads {
                #expect(worker.isRecordingOverloadReads)
                _ = worker.symbol(id)
            }
            #expect(!worker.isRecordingOverloadReads)
            #expect(symbols.isRecordingOverloadReads)
            worker.insertFlags(.abstractType, for: id)
            #expect(!worker.overloadReadsMatch(workerReads))
            return worker
        }
        #expect(!symbols.isRecordingOverloadReads)
        #expect(!worker.isRecordingOverloadReads)
        #expect(symbols.overloadReadsMatch(parentReads))
        #expect(symbols.symbol(id)?.flags.contains(.abstractType) == false)
        #expect(worker.symbol(id)?.flags.contains(.abstractType) == true)
        symbols.insertFlags(.abstractType, for: id)
        #expect(!symbols.overloadReadsMatch(parentReads))
    }

    @Test func callResolutionCacheTracksTransitiveNominalReads() {
        let setup = makeSemaModule()
        let ctx = setup.ctx, types = setup.types, symbols = setup.symbols
        types.symbolTable = symbols
        func symbol(_ name: String, kind: SymbolKind, owner: String? = nil, flags: SymbolFlags = []) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(
                kind: kind, name: interned, fqName: owner.map { [setup.interner.intern($0), interned] } ?? [interned],
                declSite: nil, visibility: .public, flags: flags
            )
        }

        let ft = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let unrelated = symbol("Unrelated", kind: .class)
        func check(_ name: String, inherit: Bool = false, reverse: Bool = false,
                   change: (SymbolID, SymbolID, SymbolID) -> Void) {
            let interface = symbol(name, kind: .interface, flags: [.funInterface])
            let base = inherit ? symbol(name + "Base", kind: .interface) : interface
            let member = symbol("invoke", kind: .function, owner: inherit ? name + "Base" : name, flags: [.abstractType])
            symbols.setParentSymbol(base, for: member)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: member)
            if inherit {
                symbols.setDirectSupertypes([base], for: interface)
                types.setNominalDirectSupertypes([base], for: interface)
            }
            let interfaceType = types.make(.classType(ClassType(classSymbol: interface)))
            let fn = symbol(name + "Fn", kind: .function)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [reverse ? ft : interfaceType], returnType: types.intType
            ), for: fn)
            let call = CallExpr(range: makeRange(), calleeName: setup.interner.intern(name + "Fn"),
                                args: [CallArg(type: reverse ? interfaceType : ft, isLambdaLiteral: !reverse)])
            let resolver = OverloadResolver()
            let cache = SemaCacheContext()
            resolver.cacheContext = cache
            func resolve(_ resolver: OverloadResolver) -> ResolvedCall {
                resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
            }
            #expect(resolve(resolver).chosenCallee == fn)
            #expect(resolve(resolver).chosenCallee == fn)
            #expect(cache.callResolutionHits == 1)

            // Do not impose a global symbol mutation epoch: an unrelated
            // declaration is not a dependency of this successful call.
            symbols.insertFlags(.inlineFunction, for: unrelated)
            #expect(resolve(resolver).chosenCallee == fn)
            #expect(cache.callResolutionHits == 2)
            change(interface, base, member)
            let expected = resolve(OverloadResolver())
            let observed = resolve(resolver)
            #expect(expected.chosenCallee == nil)
            #expect(observed.chosenCallee == expected.chosenCallee)
            #expect(observed.parameterMapping == expected.parameterMapping)
            #expect(observed.substitutedTypeArguments == expected.substitutedTypeArguments)
            #expect(observed.diagnostic == expected.diagnostic)
            #expect(cache.callResolutionMisses == 2)
            #expect(cache.callResolutionHits == 2)
        }

        check("Flag") { interface, _, _ in symbols.removeFlags(.funInterface, for: interface) }
        check("Abstract") { _, _, member in symbols.removeFlags(.abstractType, for: member) }
        check("Signature") { _, _, member in
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.intType], returnType: types.intType), for: member)
        }
        check("NewMember") { interface, _, _ in
            let extra = symbol("extra", kind: .function, owner: "NewMember", flags: [.abstractType])
            symbols.setParentSymbol(interface, for: extra)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: extra)
        }
        check("InheritedSignature", inherit: true) { _, _, member in
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.stringType), for: member)
        }
        check("InheritedEdge", inherit: true) { interface, _, _ in
            symbols.setDirectSupertypes([], for: interface)
        }
        check("Reparent", inherit: true) { _, _, member in
            symbols.setParentSymbol(symbol("Other", kind: .interface), for: member)
        }
        check("Reverse", reverse: true) { _, _, member in symbols.removeFlags(.abstractType, for: member) }

        // Dependencies include rejected candidates: an interface becoming
        // a SAM can steal the call from a previously successful fallback.
        let newSAM = symbol("NewSAM", kind: .interface)
        let abstract = symbol("run", kind: .function, owner: "NewSAM", flags: [.abstractType])
        symbols.setParentSymbol(newSAM, for: abstract)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: abstract)
        let samType = types.make(.classType(ClassType(classSymbol: newSAM)))
        let samCandidate = symbol("newSAMCandidate", kind: .function)
        let anyCandidate = symbol("anyCandidate", kind: .function)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [samType], returnType: types.intType), for: samCandidate)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.anyType], returnType: types.intType), for: anyCandidate)
        let candidates = [samCandidate, anyCandidate]
        let samCall = CallExpr(range: makeRange(), calleeName: setup.interner.intern("choose"),
                               args: [CallArg(type: ft, isLambdaLiteral: true)])
        let samResolver = OverloadResolver()
        let samCache = SemaCacheContext()
        samResolver.cacheContext = samCache
        #expect(samResolver.resolveCall(candidates: candidates, call: samCall, expectedType: nil, ctx: ctx).chosenCallee == anyCandidate)
        #expect(samResolver.resolveCall(candidates: candidates, call: samCall, expectedType: nil, ctx: ctx).chosenCallee == anyCandidate)
        #expect(samCache.callResolutionHits == 1)
        symbols.insertFlags(.funInterface, for: newSAM)
        let expectedNewSAM = OverloadResolver().resolveCall(candidates: candidates, call: samCall, expectedType: nil, ctx: ctx)
        let observedNewSAM = samResolver.resolveCall(candidates: candidates, call: samCall, expectedType: nil, ctx: ctx)
        #expect(expectedNewSAM.chosenCallee == samCandidate)
        #expect(observedNewSAM.chosenCallee == expectedNewSAM.chosenCallee)
        #expect(observedNewSAM.parameterMapping == expectedNewSAM.parameterMapping)
        #expect(observedNewSAM.diagnostic == expectedNewSAM.diagnostic)
        #expect(samCache.callResolutionHits == 1)
        #expect(samCache.callResolutionMisses == 2)

        // A nominal's special builtin identity changes subtype normalization
        // even though the signature and the TypeIDs are unchanged.
        let stringSymbol = symbol("DisguisedString", kind: .class)
        let disguisedString = types.make(.classType(ClassType(classSymbol: stringSymbol)))
        types.stringClassSymbol = stringSymbol
        let fn = symbol("builtinFn", kind: .function)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.stringType], returnType: types.intType
        ), for: fn)
        let call = CallExpr(range: makeRange(), calleeName: setup.interner.intern("builtinFn"),
                            args: [CallArg(type: disguisedString)])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx).chosenCallee == fn)
        types.stringClassSymbol = stringSymbol
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx).chosenCallee == fn)
        #expect(cache.callResolutionHits == 1)
        types.stringClassSymbol = nil
        let expected = OverloadResolver().resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        let observed = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        #expect(expected.chosenCallee == nil)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 1)
    }

    @Test func callResolutionCacheTracksFreshCaptureAllocation() throws {
        let setup = makeSemaModule()
        let ctx = setup.ctx, symbols = setup.symbols, types = setup.types
        types.symbolTable = symbols
        func symbol(_ name: String, kind: SymbolKind) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(kind: kind, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public, flags: [])
        }
        let kClass = symbol("KClass", kind: .interface)
        types.kClassInterfaceSymbol = kClass
        let t = symbol("T", kind: .typeParameter)
        let fn = symbol("f", kind: .function)
        let tt = types.make(.typeParam(TypeParamType(symbol: t)))
        let parameter = types.make(.kClassType(KClassType(argument: tt)))
        let projected = types.make(.classType(ClassType(classSymbol: kClass, args: [.out(types.stringType)])))
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [parameter], returnType: tt, typeParameterSymbols: [t]
        ), for: fn)
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        var observedIdentities: Set<Int> = []
        var referenceIdentities: Set<Int> = []
        for index in 0..<3 {
            let call = CallExpr(range: makeRange(start: index * 10, end: index * 10 + 1),
                                calleeName: setup.interner.intern("f"), args: [CallArg(type: projected)])
            let actual = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
            let reference = OverloadResolver().resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
            #expect(actual.chosenCallee == fn)
            #expect(actual.chosenCallee == reference.chosenCallee)
            #expect(actual.parameterMapping == reference.parameterMapping)
            let inferred = try #require(actual.substitutedTypeArguments.values.first)
            let uncached = try #require(reference.substitutedTypeArguments.values.first)
            guard case let .typeParam(a) = types.kind(of: inferred),
                  case let .typeParam(b) = types.kind(of: uncached)
            else { Issue.record("Expected fresh capture substitutions"); return }
            let capture = try #require(a.capture), expected = try #require(b.capture)
            #expect(capture.lower == expected.lower)
            #expect(capture.upper == expected.upper)
            #expect(capture.writeForbidden == expected.writeForbidden)
            #expect(observedIdentities.insert(capture.identity).inserted)
            #expect(referenceIdentities.insert(expected.identity).inserted)
        }
        #expect(observedIdentities.isDisjoint(with: referenceIdentities))
        #expect(cache.callResolutionHits == 0)
        #expect(cache.callResolutionMisses == 3)

        // A fresh capture while reading a deferred signature belongs to
        // key construction, not the uncached resolution body. Do not store
        // that first result; an allocation-free retry can then be memoized.
        let stable = symbol("stable", kind: .function)
        let stableSignature = FunctionSignature(parameterTypes: [types.intType], returnType: types.intType)
        symbols.setFunctionSignature(stableSignature, for: stable)
        symbols.deferFunctionSignatures([stable]) { _ in
            _ = types.makeCapturedType(parameter: t, lower: types.nothingType, upper: types.stringType)
            symbols.setFunctionSignature(stableSignature, for: stable)
        }
        let stableCall = CallExpr(range: makeRange(), calleeName: setup.interner.intern("stable"),
                                  args: [CallArg(type: types.intType)])
        let stableResolver = OverloadResolver()
        let stableCache = SemaCacheContext()
        stableResolver.cacheContext = stableCache
        for _ in 0..<3 {
            #expect(stableResolver.resolveCall(candidates: [stable], call: stableCall, expectedType: nil, ctx: ctx).chosenCallee == stable)
        }
        #expect(stableCache.callResolutionMisses == 2)
        #expect(stableCache.callResolutionHits == 1)

        // A capture already owned by the input is not a new allocation
        // during resolution. Reusing that identity is legitimate.
        let existing = types.makeCapturedType(parameter: t, lower: types.nothingType,
                                              upper: types.stringType, writeForbidden: true)
        let existingArg = types.make(.kClassType(KClassType(argument: existing)))
        let existingCall = CallExpr(range: makeRange(), calleeName: setup.interner.intern("f"),
                                    args: [CallArg(type: existingArg)])
        let existingResolver = OverloadResolver()
        let existingCache = SemaCacheContext()
        existingResolver.cacheContext = existingCache
        for _ in 0..<3 {
            let observed = existingResolver.resolveCall(candidates: [fn], call: existingCall, expectedType: nil, ctx: ctx)
            let expected = OverloadResolver().resolveCall(candidates: [fn], call: existingCall, expectedType: nil, ctx: ctx)
            #expect(observed.chosenCallee == fn)
            #expect(observed.substitutedTypeArguments == expected.substitutedTypeArguments)
            #expect(observed.substitutedTypeArguments.values.first == existing)
        }
        #expect(existingCache.callResolutionHits == 2)
        #expect(existingCache.callResolutionMisses == 1)

        // The allocation count is a per-resolution guard, not a global
        // cache-key generation. Unrelated captures cannot invalidate hits.
        #expect(stableResolver.resolveCall(candidates: [stable], call: stableCall, expectedType: nil, ctx: ctx).chosenCallee == stable)
        #expect(stableCache.callResolutionMisses == 2)
        #expect(stableCache.callResolutionHits == 2)
    }

    @Test func callResolutionCacheTracksBundledMemberFacts() {
        let setup = makeSemaModule()
        let symbols = setup.symbols, types = setup.types
        let ctx = SemaModule(symbols: symbols, types: types, bindings: BindingTable(),
                             diagnostics: DiagnosticEngine(), interner: setup.interner)
        types.symbolTable = symbols
        func symbol(_ path: [String], kind: SymbolKind) -> SymbolID {
            let names = path.map(setup.interner.intern)
            return symbols.define(kind: kind, name: names.last!, fqName: names,
                                  declSite: nil, visibility: .public, flags: [])
        }
        let list = symbol(["kotlin", "collections", "List"], kind: .interface)
        let mutable = symbol(["kotlin", "collections", "MutableList"], kind: .interface)
        types.setNominalTypeParameterVariances([.out], for: list)
        types.setNominalTypeParameterVariances([.invariant], for: mutable)
        let lt = types.make(.classType(ClassType(classSymbol: list, args: [.invariant(types.intType)])))
        let mt = types.make(.classType(ClassType(classSymbol: mutable, args: [.invariant(types.intType)])))
        let fn = symbol(["java", "util", "Collections", "checkedList"], kind: .function)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [mt, types.intType], returnType: mt), for: fn)
        let key = BundledMemberKey(ownerFQName: ["java", "util", "Collections"].map(setup.interner.intern),
                                  name: setup.interner.intern("checkedList"), arity: 2)
        let unrelated = BundledMemberKey(ownerFQName: key.ownerFQName, name: key.name, arity: 3)
        let call = CallExpr(range: makeRange(), calleeName: key.name, args: [CallArg(type: lt), CallArg(type: types.intType)])

        ctx.bundledIndex.insert(key)
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx).chosenCallee == fn)
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx).chosenCallee == fn)
        ctx.bundledIndex.insert(unrelated)
        #expect(resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx).chosenCallee == fn)
        #expect(cache.callResolutionHits == 2)
        ctx.bundledIndex = .empty
        let expected = OverloadResolver().resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        let observed = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: ctx)
        #expect(expected.chosenCallee == nil)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionHits == 2)
        #expect(cache.callResolutionMisses == 2)

        // A missing registration is also a dependency: adding it can cause
        // the previously rejected checkedList overload to beat a fallback.
        let fallback = symbol(["user", "checkedList"], kind: .function)
        symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [types.anyType, types.intType], returnType: types.intType
        ), for: fallback)
        let candidates = [fn, fallback]
        let negativeResolver = OverloadResolver()
        let negativeCache = SemaCacheContext()
        negativeResolver.cacheContext = negativeCache
        #expect(negativeResolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: ctx).chosenCallee == fallback)
        #expect(negativeResolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: ctx).chosenCallee == fallback)
        ctx.bundledIndex.insert(unrelated)
        #expect(negativeResolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: ctx).chosenCallee == fallback)
        #expect(negativeCache.callResolutionHits == 2)
        ctx.bundledIndex.insert(key)
        let newExpected = OverloadResolver().resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: ctx)
        let newObserved = negativeResolver.resolveCall(candidates: candidates, call: call, expectedType: nil, ctx: ctx)
        #expect(newExpected.chosenCallee == fn)
        #expect(newObserved.chosenCallee == newExpected.chosenCallee)
        #expect(newObserved.parameterMapping == newExpected.parameterMapping)
        #expect(newObserved.substitutedTypeArguments == newExpected.substitutedTypeArguments)
        #expect(newObserved.diagnostic == newExpected.diagnostic)
        #expect(negativeCache.callResolutionHits == 2)
        #expect(negativeCache.callResolutionMisses == 2)
    }

    @Test(arguments: [false, true])
    func callResolutionCacheTracksLazyDefaultOwnerMaterialization(imported: Bool) {
        let setup = makeSemaModule()
        let ctx = setup.ctx, symbols = setup.symbols, types = setup.types
        types.symbolTable = symbols
        func symbol(_ name: String) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(kind: .function, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public, flags: [])
        }
        let actual = symbol("actual"), old = symbol("old"), new = symbol("new")
        let unrelated = symbol("unrelated")
        let noDefault = FunctionSignature(parameterTypes: [types.intType], returnType: types.intType)
        let yesDefault = FunctionSignature(parameterTypes: [types.intType], returnType: types.intType,
                                           valueParameterHasDefaultValues: [true])
        symbols.setFunctionSignature(noDefault, for: actual)
        symbols.setFunctionSignature(noDefault, for: old)
        symbols.setFunctionSignature(yesDefault, for: new)
        symbols.setFunctionSignature(noDefault, for: unrelated)
        let receiver = types.intType
        symbols.setInheritedDefaultsOwner(old, for: actual, receiver: receiver)
        let loader: (SymbolID) -> Void = { id in
            if id == actual {
                symbols.setInheritedDefaultsOwner(new, for: actual, receiver: receiver)
            }
        }
        if imported {
            symbols.setLazyImportedMetadataLoader(alreadyLoaded: [old, new], loader)
        } else {
            symbols.deferFunctionSignatures([actual, unrelated], loader: loader)
        }

        let call = CallExpr(range: makeRange(), calleeName: setup.interner.intern("actual"), args: [])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        func resolve(_ resolver: OverloadResolver) -> ResolvedCall {
            resolver.resolveCall(candidates: [actual], call: call, expectedType: nil,
                                 implicitReceiverType: receiver, ctx: ctx)
        }
        // The key initially reads old, then materializing the candidate's
        // signature changes the owner to new. Resolve against current facts,
        // but do not store that success against the old owner's key.
        let first = resolve(resolver)
        #expect(first.chosenCallee == actual)
        #expect(first.defaultArgumentOwner == new)
        #expect(cache.callResolutionMisses == 1)
        #expect(cache.callResolutionHits == 0)
        symbols.setInheritedDefaultsOwner(old, for: actual, receiver: receiver)
        let expected = resolve(OverloadResolver())
        let observed = resolve(resolver)
        #expect(expected.chosenCallee == nil)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 0)

        symbols.setInheritedDefaultsOwner(new, for: actual, receiver: receiver)
        #expect(resolve(resolver).defaultArgumentOwner == new)
        #expect(resolve(resolver).defaultArgumentOwner == new)
        #expect(cache.callResolutionMisses == 3)
        #expect(cache.callResolutionHits == 1)

        // Materialization elsewhere is not a global memo generation.
        _ = symbols.functionSignature(for: unrelated)
        #expect(resolve(resolver).defaultArgumentOwner == new)
        #expect(cache.callResolutionMisses == 3)
        #expect(cache.callResolutionHits == 2)
    }

    @Test func overloadReadRecordingRetainsFirstFactsAndStoredNilDuringChanges() {
        let setup = makeSemaModule()
        let symbols = setup.symbols, types = setup.types
        func symbol(_ text: String, kind: SymbolKind) -> SymbolID {
            let name = setup.interner.intern(text)
            return symbols.define(kind: kind, name: name, fqName: [name],
                                  declSite: nil, visibility: .public, flags: [])
        }
        let owner = symbol("Owner", kind: .class)
        let property = symbol("prop", kind: .property)
        let implementation = symbol("impl", kind: .function)
        let expect = symbol("expect", kind: .function)
        let actual = symbol("actual", kind: .function)
        let ownerFQName = [setup.interner.intern("Owner")]
        let key = BundledMemberKey(ownerFQName: ownerFQName, name: setup.interner.intern("f"), arity: 1)
        var bundledPresent = false

        func readFacts() {
            _ = symbols.symbol(owner)
            _ = symbols.children(of: owner)
            _ = symbols.lookup(fqName: ownerFQName)
            symbols.recordOverloadBundledMemberRead(key, present: bundledPresent)
            _ = symbols.isJVMJavaMethod(actual)
            _ = symbols.inheritedDefaultsOwner(for: implementation, receiver: types.intType)
            _ = symbols.expectActualDefaultArgumentOwner(for: actual)
            _ = symbols.propertyType(for: property)
            _ = symbols.extensionPropertyReceiverType(for: property)
        }

        let (_, stableReads) = symbols.collectOverloadReads {
            readFacts()
            readFacts()
        }
        #expect(!stableReads.changedDuringRead)
        #expect(stableReads.symbolVersions[owner] != nil)
        #expect(stableReads.memberVersions[owner] != nil)
        #expect(stableReads.fqNameVersions[ownerFQName] != nil)
        #expect(stableReads.bundledMemberFacts[key] == false)
        #expect(stableReads.jvmJavaMethodFacts[actual] == false)
        #expect(stableReads.inheritedDefaultsOwners.count == 1)
        #expect(stableReads.inheritedDefaultsOwners.values.allSatisfy { $0 == nil })
        #expect(stableReads.expectActualDefaultsOwners[actual] == .some(nil))
        #expect(stableReads.propertyTypes[property] == .some(nil))
        #expect(stableReads.extensionPropertyReceiverTypes[property] == .some(nil))

        let (_, changingReads) = symbols.collectOverloadReads {
            readFacts()
            symbols.insertFlags(.abstractType, for: owner)
            symbols.setParentSymbol(owner, for: property)
            bundledPresent = true
            symbols.markJVMJavaMethod(actual)
            symbols.setInheritedDefaultsOwner(owner, for: implementation, receiver: types.intType)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [types.intType], returnType: types.intType,
                valueParameterHasDefaultValues: [true]
            ), for: expect)
            symbols.setExpectActualLink(expect: expect, actual: actual)
            symbols.setPropertyType(types.stringType, for: property)
            symbols.setExtensionPropertyReceiverType(types.intType, for: property)
            readFacts()
            bundledPresent = false
            symbols.setInheritedDefaultsOwner(nil, for: implementation, receiver: types.intType)
            readFacts()
        }

        #expect(changingReads.changedDuringRead)
        #expect(!symbols.overloadReadsMatch(changingReads))
        #expect(changingReads.symbolVersions == stableReads.symbolVersions)
        #expect(changingReads.memberVersions == stableReads.memberVersions)
        #expect(changingReads.fqNameVersions == stableReads.fqNameVersions)
        #expect(changingReads.bundledMemberFacts == stableReads.bundledMemberFacts)
        #expect(changingReads.jvmJavaMethodFacts == stableReads.jvmJavaMethodFacts)
        #expect(changingReads.inheritedDefaultsOwners == stableReads.inheritedDefaultsOwners)
        #expect(changingReads.expectActualDefaultsOwners == stableReads.expectActualDefaultsOwners)
        #expect(changingReads.propertyTypes == stableReads.propertyTypes)
        #expect(changingReads.extensionPropertyReceiverTypes == stableReads.extensionPropertyReceiverTypes)

        symbols.setInheritedDefaultsOwner(owner, for: implementation, receiver: types.intType)
        let (_, removedRead) = symbols.collectOverloadReads {
            #expect(symbols.inheritedDefaultsOwner(for: implementation, receiver: types.intType) == owner)
            symbols.setInheritedDefaultsOwner(nil, for: implementation, receiver: types.intType)
            #expect(symbols.inheritedDefaultsOwner(for: implementation, receiver: types.intType) == nil)
        }
        #expect(removedRead.changedDuringRead)
        #expect(removedRead.inheritedDefaultsOwners.count == 1)
        #expect(removedRead.inheritedDefaultsOwners.values.allSatisfy { $0 == owner })
    }

    @Test func callResolutionCacheTracksExactDefaultOwnerReads() {
        let setup = makeSemaModule()
        let symbols = setup.symbols, types = setup.types
        func symbol(_ name: String) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(kind: .function, name: interned, fqName: [interned],
                                  declSite: nil, visibility: .public, flags: [])
        }
        let actual = symbol("actual"), owner = symbol("owner")
        let receiver = types.intType
        let (_, missingRead) = symbols.collectOverloadReads {
            #expect(symbols.inheritedDefaultsOwner(for: actual, receiver: receiver) == nil)
        }
        symbols.setInheritedDefaultsOwner(owner, for: actual, receiver: types.longType)
        #expect(symbols.overloadReadsMatch(missingRead))
        symbols.setInheritedDefaultsOwner(owner, for: actual, receiver: receiver)
        #expect(!symbols.overloadReadsMatch(missingRead))
        let (_, presentRead) = symbols.collectOverloadReads {
            #expect(symbols.inheritedDefaultsOwner(for: actual, receiver: receiver) == owner)
        }
        symbols.setInheritedDefaultsOwner(owner, for: actual, receiver: receiver)
        #expect(symbols.overloadReadsMatch(presentRead))
        symbols.setInheritedDefaultsOwner(nil, for: actual, receiver: receiver)
        #expect(!symbols.overloadReadsMatch(presentRead))
    }

    @Test func callResolutionCacheTracksJVMJavaMethodFacts() {
        let setup = makeSemaModule()
        let ctx = setup.ctx, types = setup.types, symbols = setup.symbols
        types.symbolTable = symbols
        func symbol(_ name: String, kind: SymbolKind, owner: String? = nil, flags: SymbolFlags = []) -> SymbolID {
            let interned = setup.interner.intern(name)
            return symbols.define(
                kind: kind, name: interned, fqName: owner.map { [setup.interner.intern($0), interned] } ?? [interned],
                declSite: nil, visibility: .public, flags: flags
            )
        }
        let sam = symbol("JavaSAM", kind: .interface, flags: [.funInterface])
        let method = symbol("run", kind: .function, owner: "JavaSAM", flags: [.abstractType])
        symbols.setParentSymbol(sam, for: method)
        let platform = types.withNullability(.platformType, for: types.stringType)
        let nullable = types.withNullability(.nullable, for: types.stringType)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: platform), for: method)
        let samType = types.make(.classType(ClassType(classSymbol: sam)))
        let functionType = types.make(.functionType(FunctionType(params: [], returnType: nullable)))
        let adapted = symbol("adapted", kind: .function)
        let fallback = symbol("fallback", kind: .function)
        let unrelated = symbol("unrelated", kind: .function)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [samType], returnType: types.intType), for: adapted)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.anyType], returnType: types.intType), for: fallback)
        let call = CallExpr(range: makeRange(), calleeName: setup.interner.intern("choose"),
                            args: [CallArg(type: functionType, isLambdaLiteral: true)])
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        func resolve(_ resolver: OverloadResolver) -> ResolvedCall {
            resolver.resolveCall(candidates: [adapted, fallback], call: call, expectedType: nil, ctx: ctx)
        }

        // The initially rejected SAM becomes viable when its abstract method
        // is known to originate in Java, changing platform nullability.
        #expect(resolve(resolver).chosenCallee == fallback)
        #expect(resolve(resolver).chosenCallee == fallback)
        #expect(cache.callResolutionHits == 1)
        symbols.markJVMJavaMethod(unrelated)
        #expect(resolve(resolver).chosenCallee == fallback)
        #expect(cache.callResolutionHits == 2)
        symbols.markJVMJavaMethod(method)
        let expected = resolve(OverloadResolver())
        let observed = resolve(resolver)
        #expect(expected.chosenCallee == adapted)
        #expect(observed.chosenCallee == expected.chosenCallee)
        #expect(observed.parameterMapping == expected.parameterMapping)
        #expect(observed.substitutedTypeArguments == expected.substitutedTypeArguments)
        #expect(observed.diagnostic == expected.diagnostic)
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 2)
        #expect(resolve(resolver).chosenCallee == adapted)
        #expect(cache.callResolutionHits == 3)

        // Selection queries Java provenance on the candidates themselves,
        // distinct from effective SAM-method adaptation. Capture both facts
        // through real overload resolution with two viable candidates.
        symbols.markJVMJavaMethod(adapted)
        let (_, selectionReads) = symbols.collectOverloadReads {
            #expect(resolve(OverloadResolver()).chosenCallee == adapted)
        }
        #expect(selectionReads.jvmJavaMethodFacts[method] == true)
        #expect(selectionReads.jvmJavaMethodFacts[adapted] == true)
        #expect(selectionReads.jvmJavaMethodFacts[fallback] == false)
        #expect(symbols.overloadReadsMatch(selectionReads))
        symbols.markJVMJavaMethod(adapted) // Idempotent positive membership.
        #expect(symbols.overloadReadsMatch(selectionReads))
        symbols.markJVMJavaMethod(fallback)
        #expect(!symbols.overloadReadsMatch(selectionReads))

        let pending = symbol("pending", kind: .function)
        let (_, changingReads) = symbols.collectOverloadReads {
            #expect(!symbols.isJVMJavaMethod(pending))
            symbols.markJVMJavaMethod(pending)
            #expect(symbols.isJVMJavaMethod(pending))
        }
        #expect(changingReads.changedDuringRead)
        #expect(!symbols.overloadReadsMatch(changingReads))
    }

    @Test func testCallResolutionCacheKeyDistinguishesDifferentCandidates() {
        let setup = makeSemaModule()
        let interner = setup.interner
        let symbols = setup.symbols
        let types = setup.types

        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))

        let fnA = symbols.define(
            kind: .function, name: interner.intern("f"),
            fqName: [interner.intern("test"), interner.intern("fA")],
            declSite: nil, visibility: .public, flags: []
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: intType),
            for: fnA
        )

        let fnB = symbols.define(
            kind: .function, name: interner.intern("f"),
            fqName: [interner.intern("test"), interner.intern("fB")],
            declSite: nil, visibility: .public, flags: []
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: boolType),
            for: fnB
        )

        let call = CallExpr(
            range: makeRange(start: 10, end: 20),
            calleeName: interner.intern("f"),
            args: [CallArg(type: intType)]
        )

        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache

        let resultA = resolver.resolveCall(
            candidates: [fnA], call: call, expectedType: nil, ctx: setup.ctx
        )
        let resultB = resolver.resolveCall(
            candidates: [fnB], call: call, expectedType: nil, ctx: setup.ctx
        )

        // Different candidates should produce different results
        #expect(resultA.chosenCallee == fnA)
        #expect(resultB.chosenCallee == fnB)
        #expect(cache.callResolutionMisses == 2, "Different candidate sets must be separate cache entries")
    }

    // MARK: - Differential Verification (cache ON vs OFF produce same diagnostics)

    @Test func testCallResolutionCachePreservesIntegerLiteralValues() {
        let setup = makeSemaModule()
        let name = setup.interner.intern("narrow")
        let fn = setup.symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: nil, visibility: .public, flags: []
        )
        setup.symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [setup.types.byteType], returnType: setup.types.byteType),
            for: fn
        )
        let resolver = OverloadResolver()
        let cache = SemaCacheContext()
        resolver.cacheContext = cache
        for value: Int64 in [127, 128] {
            let call = CallExpr(
                range: makeRange(start: 10, end: 20), calleeName: name,
                args: [CallArg(type: setup.types.intType, signedIntegerLiteral: value)]
            )
            let result = resolver.resolveCall(candidates: [fn], call: call, expectedType: nil, ctx: setup.ctx)
            #expect((result.chosenCallee == fn) == (value == 127))
        }
        let variableCall = CallExpr(
            range: makeRange(start: 20, end: 30), calleeName: name,
            args: [CallArg(type: setup.types.intType)]
        )
        let result = resolver.resolveCall(candidates: [fn], call: variableCall, expectedType: nil, ctx: setup.ctx)
        #expect(result.chosenCallee == nil)
        #expect(cache.callResolutionMisses == 3)
        #expect(cache.callResolutionHits == 0)
    }

    @Test func testDifferentialVerificationSimpleFunction() throws {
        let source = """
        fun add(a: Int, b: Int): Int = a + b
        fun main() {
            val result = add(1, 2)
        }
        """

        // Without cache
        let ctxNoCache = try semaContext(from: source, includeStdlib: true)
        let diagsNoCache = ctxNoCache.diagnostics.diagnostics

        // With cache
        let ctxCached = try semaContext(from: source, frontendFlags: ["sema-cache"], includeStdlib: true)
        let diagsCached = ctxCached.diagnostics.diagnostics

        #expect(
            diagsNoCache.map(\.code).sorted() == diagsCached.map(\.code).sorted(),
            "Diagnostic codes must be identical with and without sema-cache"
        )
    }
}
