import Foundation
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFallbackElementTypeTests {
    @Test
    func catalogCallbackExpectationsPreserveReceiverElementAndResultTypes() throws {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let types = fixture.types
        let range = makeRange()
        let callback = fixture.astArena.appendExpr(.nameRef(fixture.interner.intern("callback"), range))
        let args = [CallArgument(expr: callback)]
        let elementType = types.makeNullable(types.stringType)

        #expect(fixture.driver.callChecker.collectionFallbackLambdaExpectation(
            memberName: fixture.interner.intern("forEach"), argCount: args.count,
            receiverElementType: elementType, isMapReceiver: false, isSetReceiver: false,
            args: args, ctx: ctx, interner: fixture.interner, sema: fixture.sema
        ) == nil)
        for name in ["indexOfFirst", "indexOfLast"] {
            let memberName = fixture.interner.intern(name)
            let expectation = try #require(fixture.driver.callChecker.collectionFallbackLambdaExpectation(
                memberName: memberName, argCount: args.count,
                receiverElementType: elementType, isMapReceiver: false, isSetReceiver: false,
                args: args, ctx: ctx,
                interner: fixture.interner, sema: fixture.sema
            ))
            let functionType = types.make(.functionType(FunctionType(
                params: [elementType], returnType: types.booleanType, isSuspend: false, nullability: .nonNull
            )))
            #expect(expectation.argumentIndex == 0)
            #expect(expectation.expectedType == functionType)
            fixture.bindings.bindExprType(callback, type: functionType)
            #expect(fixture.driver.callChecker.collectionFallbackResultType(
                memberName: memberName, receiverElementType: elementType,
                isMapReceiver: false, isListReceiver: false, isSetReceiver: false,
                isSequenceReceiver: true, args: args, ctx: ctx,
                sema: fixture.sema, interner: fixture.interner
            ) == types.intType)
        }
    }

    @Test(arguments: ["absent", "factoryOnly", "factoryFirst", "nominalFirst"], [false, true])
    func fallbackCallbackExpectationsRequireActualCanonicalNominals(order: String, imported: Bool) throws {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let symbols = fixture.symbols
        let types = fixture.types
        let interner = fixture.interner
        let flags: SymbolFlags = imported ? [.importedLibrary] : []

        func define(_ path: [String], kind: SymbolKind) -> SymbolID {
            symbols.define(kind: kind, name: interner.intern(path.last!),
                           fqName: path.map(interner.intern), declSite: nil,
                           visibility: .public, flags: flags)
        }

        func colliding(_ path: [String]) -> SymbolID? {
            _ = define(["foreign", path.last!], kind: .interface)
            var nominal: SymbolID?
            if order == "nominalFirst" {
                nominal = define(path, kind: .interface)
            }
            if order != "absent" {
                let factory = define(path, kind: .function)
                let signature = FunctionSignature(parameterTypes: [types.stringType], returnType: types.stringType)
                symbols.setFunctionSignature(signature, for: factory)
                #expect(symbols.functionSignature(for: factory) == signature)
                if order != "nominalFirst" {
                    #expect(symbols.lookup(fqName: path.map(interner.intern)) == factory)
                }
            }
            if order == "factoryFirst" {
                nominal = define(path, kind: .interface)
            }
            return nominal
        }

        let list = colliding(["kotlin", "collections", "List"])
        let comparator = colliding(["kotlin", "Comparator"])
        let range = makeRange()
        let callback = fixture.astArena.appendExpr(.callableRef(receiver: nil, member: interner.intern("callback"), range: range))
        let scalar = fixture.astArena.appendExpr(.nameRef(interner.intern("size"), range))
        let element = types.makeNullable(types.stringType)
        func nominalType(_ owner: SymbolID?, argument: TypeArg) -> TypeID {
            guard let owner else { return types.anyType }
            return types.make(.classType(ClassType(classSymbol: owner, args: [argument], nullability: .nonNull)))
        }
        let callbackType = types.make(.functionType(FunctionType(
            params: [nominalType(list, argument: .invariant(element))],
            returnType: types.nullableAnyType, isSuspend: false, nullability: .nonNull
        )))

        for (name, arity) in [("chunked", 2), ("windowed", 2), ("windowed", 3), ("windowed", 4), ("sortedWith", 1)] {
            let args = Array(repeating: CallArgument(expr: scalar), count: arity - 1) + [CallArgument(expr: callback)]
            let expectation = try #require(fixture.driver.callChecker.collectionFallbackLambdaExpectation(
                memberName: interner.intern(name), argCount: arity,
                receiverElementType: element, isMapReceiver: false, isSetReceiver: false,
                args: args, ctx: ctx, interner: interner, sema: fixture.sema
            ))
            #expect(expectation.argumentIndex == arity - 1)
            #expect(expectation.expectedType == (name == "sortedWith"
                ? nominalType(comparator, argument: .in(element)) : callbackType))
        }
    }

    @Test(arguments: [false, true])
    func fallbackResultsRequireCanonicalNominalsRatherThanForeignNamesOrFactories(canonical: Bool) throws {
        let fixture = makeTypeCheckFixture()
        let types = fixture.types
        let interner = fixture.interner
        let symbols = fixture.symbols

        func define(_ components: [String], kind: SymbolKind) -> SymbolID {
            symbols.define(
                kind: kind, name: interner.intern(components.last!),
                fqName: components.map(interner.intern), declSite: nil, visibility: .public
            )
        }
        func collidingName(_ name: String, package: [String], kind: SymbolKind) -> SymbolID? {
            let foreign = define(["foreign", name], kind: kind)
            let factory = define(package + [name], kind: .function)
            #expect(symbols.lookupByShortName(interner.intern(name)).first == foreign)
            if canonical {
                let nominal = define(package + [name], kind: kind)
                #expect(symbols.lookupNominal(fqName: (package + [name]).map(interner.intern)) == nominal)
                return nominal
            }
            #expect(symbols.lookupNominal(fqName: (package + [name]).map(interner.intern)) == factory)
            return nil
        }
        let collections = ["kotlin", "collections"]
        let list = collidingName("List", package: collections, kind: .interface)
        let mutableList = collidingName("MutableList", package: collections, kind: .interface)
        let pair = collidingName("Pair", package: ["kotlin"], kind: .class)
        let range = makeRange()
        let scalar = fixture.astArena.appendExpr(.nameRef(interner.intern("size"), range))
        fixture.bindings.bindExprType(scalar, type: types.intType)
        let transform = fixture.astArena.appendExpr(.nameRef(interner.intern("transform"), range))
        fixture.bindings.bindExprType(transform, type: types.make(.functionType(FunctionType(
            params: [types.stringType], returnType: types.intType, isSuspend: false, nullability: .nonNull
        ))))
        let ctx = fixture.makeInferenceContext()

        func result(_ name: String, args: [CallArgument] = [], element: TypeID? = nil) -> TypeID {
            fixture.driver.callChecker.collectionFallbackResultType(
                memberName: interner.intern(name), receiverElementType: element ?? types.stringType,
                isMapReceiver: false, isListReceiver: true, isSetReceiver: false,
                args: args, ctx: ctx, sema: fixture.sema, interner: interner
            )
        }
        func nominal(_ symbol: SymbolID?, _ arguments: [TypeArg]) -> TypeID {
            guard let symbol else { return types.anyType }
            return types.make(.classType(ClassType(classSymbol: symbol, args: arguments)))
        }

        #expect(result("toList") == nominal(list, [.invariant(types.stringType)]))
        #expect(result("toMutableList") == nominal(mutableList, [.invariant(types.stringType)]))
        #expect(result("sorted") == nominal(list, [.invariant(types.stringType)]))
        #expect(result("shuffled") == nominal(list, [.invariant(types.stringType)]))
        #expect(result("chunked", args: [CallArgument(expr: scalar)]) ==
                nominal(list, [.out(nominal(list, [.out(types.stringType)]))]))
        #expect(result("chunked", args: [CallArgument(expr: scalar), CallArgument(expr: transform)]) ==
                nominal(list, [.out(types.intType)]))
        #expect(result("windowed", args: [CallArgument(expr: scalar)]) ==
                nominal(list, [.out(nominal(list, [.invariant(types.stringType)]))]))
        #expect(result("requireNoNulls", element: types.makeNullable(types.stringType)) ==
                nominal(list, [.invariant(types.stringType)]))
        let pairElement = nominal(pair, [.out(types.intType), .out(types.stringType)])
        #expect(result("unzip", element: pairElement) ==
                nominal(pair, [.out(nominal(list, [.invariant(types.intType)])),
                               .out(nominal(list, [.invariant(types.stringType)]))]))
    }

    @Test
    func catalogSequenceResultsNarrowOnlyRequireNoNulls() {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let types = fixture.types
        let sequence = fixture.sema.symbols.define(
            kind: .interface,
            name: fixture.interner.intern("Sequence"),
            fqName: ["kotlin", "sequences", "Sequence"].map(fixture.interner.intern),
            declSite: nil, visibility: .public, flags: []
        )
        let nullableElement = types.makeNullable(types.stringType)
        for (member, element) in [
            ("requireNoNulls", types.stringType),
            ("sortedDescending", nullableElement),
            ("shuffled", nullableElement),
        ] {
            let result = fixture.driver.callChecker.collectionFallbackResultType(
                memberName: fixture.interner.intern(member), receiverElementType: nullableElement,
                isMapReceiver: false, isListReceiver: false, isSetReceiver: false,
                isSequenceReceiver: true, args: [], ctx: ctx,
                sema: fixture.sema, interner: fixture.interner
            )
            #expect(result == types.make(.classType(ClassType(
                classSymbol: sequence, args: [.out(element)], nullability: .nonNull
            ))))
        }
    }

    @Test
    func collectionReturningClassificationKeepsExistingMarks() {
        let fixture = makeTypeCheckFixture()
        let checker = fixture.driver.callChecker
        for name in ["asSequence", "requireNoNulls", "toList", "sorted", "chunked", "windowed",
                     "shuffled", "sortedDescending", "sortedByDescending", "sortedWith",
                     "toCollection", "toMutableList"] {
            let id = fixture.interner.intern(name)
            #expect(checker.isCollectionReturningMember(id, interner: fixture.interner))
        }
        for name in ["forEach", "contains", "count", "indexOf", "get", "none", "unrelatedMember", "plus", "minus"] {
            let id = fixture.interner.intern(name)
            #expect(!checker.isCollectionReturningMember(id, interner: fixture.interner))
        }
    }

    @Test
    func nullableAliasAndDeclaredUpperBoundPreserveTheElementType() throws {
        let context = try semaContext(from: """
        package fallback

        typealias NullableStrings = List<String?>
        fun alias(values: NullableStrings?) {}
        fun <T : List<String?>> bounded(values: T?) {}
        fun star(values: List<*>?) {}
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let fixture = Fixture(sema: sema, ast: ast, interner: context.interner)

        func parameter(_ name: String) throws -> TypeID {
            let function = try #require(sema.symbols.lookup(fqName: ["fallback", name].map(context.interner.intern)))
            return try #require(sema.symbols.functionSignature(for: function)?.parameterTypes.first)
        }

        let nullableString = sema.types.makeNullable(sema.types.stringType)
        #expect(fixture.element(try parameter("alias")) == nullableString)
        #expect(fixture.element(try parameter("bounded")) == nullableString)
        #expect(fixture.element(try parameter("star")) == sema.types.anyType)
    }

    @Test
    func searchesBoundsAndIntersectionsInOrderThroughACycle() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let symbols = fixture.sema.symbols
        let outer = fixture.symbol(["T"], kind: .typeParameter)
        let inner = fixture.symbol(["U"], kind: .typeParameter)
        let t = types.make(.typeParam(TypeParamType(symbol: outer)))
        let u = types.make(.typeParam(TypeParamType(symbol: inner)))
        let stringList = fixture.nominal(["kotlin", "collections", "List"], args: [.out(types.stringType)])
        let intSet = fixture.nominal(["kotlin", "collections", "Set"], args: [.invariant(types.intType)])
        let star = fixture.nominal(["kotlin", "collections", "List"], args: [.star])
        let missingClass = types.make(.classType(ClassType(classSymbol: .invalid, args: [.out(types.booleanType)])))

        symbols.setTypeParameterUpperBounds([types.anyType, u, intSet], for: outer)
        symbols.setTypeParameterUpperBounds([types.make(.intersection([types.makeNullable(t), missingClass, stringList]))], for: inner)
        #expect(fixture.element(t) == types.stringType)

        symbols.setTypeParameterUpperBounds([intSet, u], for: outer)
        #expect(fixture.element(t) == types.intType)

        let recursiveIntersection = types.make(.intersection([t, stringList]))
        symbols.setTypeParameterUpperBounds([recursiveIntersection, intSet], for: outer)
        #expect(fixture.element(recursiveIntersection) == types.stringType)

        symbols.setTypeParameterUpperBounds([star, intSet], for: outer)
        #expect(fixture.element(t) == types.anyType)

        symbols.setTypeParameterUpperBounds([u], for: outer)
        symbols.setTypeParameterUpperBounds([t], for: inner)
        #expect(fixture.element(t) == types.anyType)
    }

    @Test
    func collectionFallbackDoesNotAdmitMapOnlyOrUnrelatedNames() {
        let fixture = Fixture()
        func admits(_ name: String, map: Bool, list: Bool = false, mutable: Bool = false) -> Bool {
            fixture.driver.callChecker.isSupportedCollectionFallbackMember(
                fixture.interner.intern(name),
                isIterableReceiver: !map,
                isNominalIterableReceiver: !map,
                isListReceiver: list,
                isSequenceReceiver: false,
                isMapReceiver: map,
                isSetReceiver: false,
                isMutableCollectionReceiver: mutable,
                isMutableListReceiver: mutable && list,
                interner: fixture.interner
            )
        }
        // The Map source declarations own these ordinary calls; the collection
        // compatibility predicate should not introduce them as legacy members.
        #expect(!admits("containsKey", map: true))
        #expect(!admits("containsKey", map: true, mutable: true))
        #expect(!admits("contains", map: true))
        #expect(!admits("forEach", map: true))
        #expect(!admits("requireNoNulls", map: true))
        #expect(admits("contains", map: false, list: true))
        #expect(!admits("forEach", map: false, list: true))
        #expect(admits("requireNoNulls", map: false, list: true))
        // List.get has an actual typed nominal declaration even in bare mode.
        #expect(!admits("get", map: false, list: true))
        #expect(!admits("get", map: true))
        #expect(admits("sortBy", map: false, list: true, mutable: true))
        #expect(!admits("sortBy", map: false, list: true))
        #expect(!admits("unrelatedMember", map: true))
        #expect(!admits("unrelatedMember", map: false, list: true))
    }

    @Test
    func mapEntryUsesBothProjectionsAndRequiresItsNominalSymbol() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let map = fixture.nominal(["kotlin", "collections", "Map"], args: [.star, .in(types.stringType)])

        #expect(fixture.element(map) == types.anyType)
        let entry = fixture.symbol(["kotlin", "collections", "Map", "Entry"])
        #expect(fixture.element(map) == types.make(.classType(ClassType(
            classSymbol: entry, args: [.out(types.anyType), .out(types.stringType)]
        ))))
        let malformed = fixture.nominal(["kotlin", "collections", "Map"], args: [.invariant(types.intType)])
        #expect(fixture.element(malformed) == types.intType)
    }

    @Test
    func setClassificationDistinguishesCanonicalMutableAndForeignNames() throws {
        func classify(_ components: [String], fqName: [String]? = nil) throws -> (Bool, Bool) {
            // Distinct nominal fixtures with an empty FQName must not share
            // a symbol table: define reuses an existing matching nominal.
            let fixture = Fixture()
            let names = KnownCompilerNames(interner: fixture.interner)
            let id = fixture.symbol(components, fqName: fqName)
            let symbol = try #require(fixture.sema.symbols.symbol(id))
            #expect(symbol.name == fixture.interner.intern(components.last!))
            #expect(symbol.fqName == (fqName ?? components).map(fixture.interner.intern))
            return (names.isSetLikeSymbol(symbol), names.isMutableSetSymbol(symbol))
        }

        let readOnly = try classify(["kotlin", "collections", "Set"])
        #expect(readOnly.0 && !readOnly.1)
        let unqualifiedReadOnly = try classify(["Set"], fqName: [])
        #expect(unqualifiedReadOnly.0 && !unqualifiedReadOnly.1)
        for components in [["kotlin", "collections", "MutableSet"], ["kotlin", "collections", "HashSet"],
                           ["kotlin", "collections", "LinkedHashSet"], ["java", "util", "TreeSet"],
                           ["java", "util", "SortedSet"], ["java", "util", "NavigableSet"]] {
            let result = try classify(components)
            #expect(result.0 && result.1)
        }
        for name in ["MutableSet", "HashSet", "LinkedHashSet"] {
            let result = try classify([name], fqName: [])
            #expect(result.0 && result.1)
        }
        for name in ["Set", "MutableSet", "HashSet", "LinkedHashSet", "TreeSet"] {
            let result = try classify(["shadow", name])
            #expect(!result.0 && !result.1)
        }
    }

    @Test
    func primitiveArrayFallbackUsesKotlinAndUnqualifiedNames() {
        let fixture = Fixture()
        let types = fixture.sema.types
        #expect(fixture.element(fixture.nominal(["kotlin", "IntArray"])) == types.intType)
        #expect(fixture.element(fixture.nominal(["CharArray"], fqName: [])) == types.charType)
        #expect(fixture.element(fixture.nominal(["shadow", "IntArray"])) == types.anyType)
    }

    @Test
    func sourceRangeElementPrecedesNominalProjections() {
        let fixture = Fixture()
        let types = fixture.sema.types
        let range = fixture.nominal(["kotlin", "ranges", "IntRange"], args: [.out(types.stringType)], kind: .class)
        let progression = fixture.nominal(["kotlin", "ranges", "IntProgression"], args: [.star], kind: .class)

        #expect(fixture.element(range) == types.intType)
        #expect(fixture.element(progression) == types.intType)

        // Only canonical classes provide the fixed source-range element.
        // A same-named interface retains the ordinary projection fallback.
        let invalid = Fixture()
        let invalidTypes = invalid.sema.types
        let wrongRange = invalid.nominal(["kotlin", "ranges", "IntRange"], args: [.out(invalidTypes.stringType)])
        let wrongProgression = invalid.nominal(["kotlin", "ranges", "IntProgression"], args: [.star])
        #expect(invalid.element(wrongRange) == invalidTypes.stringType)
        #expect(invalid.element(wrongProgression) == invalidTypes.anyType)
    }

    private struct Fixture {
        let sema: SemaModule
        let interner: StringInterner
        let driver: TypeCheckDriver

        init(
            sema: SemaModule = makeSemaModule().ctx,
            ast: ASTModule = ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0),
            interner: StringInterner = StringInterner()
        ) {
            self.sema = sema
            self.interner = interner
            driver = TypeCheckDriver(
                ast: ast,
                sema: sema,
                solver: ConstraintSolver(),
                resolver: OverloadResolver(),
                dataFlow: DataFlowAnalyzer(),
                interner: interner,
                diagnostics: sema.diagnostics
            )
        }

        func element(_ type: TypeID) -> TypeID {
            let receiver = ExprID(rawValue: .max)
            sema.bindings.bindExprType(receiver, type: type)
            return driver.callChecker.collectionFallbackElementType(receiverID: receiver, sema: sema, interner: interner)
        }

        func symbol(_ components: [String], kind: SymbolKind = .interface, fqName: [String]? = nil) -> SymbolID {
            sema.symbols.define(
                kind: kind,
                name: interner.intern(components.last!),
                fqName: (fqName ?? components).map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: []
            )
        }

        func nominal(
            _ components: [String], args: [TypeArg] = [], kind: SymbolKind = .interface,
            fqName: [String]? = nil
        ) -> TypeID {
            let nominal = symbol(components, kind: kind, fqName: fqName)
            return sema.types.make(.classType(ClassType(classSymbol: nominal, args: args)))
        }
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
