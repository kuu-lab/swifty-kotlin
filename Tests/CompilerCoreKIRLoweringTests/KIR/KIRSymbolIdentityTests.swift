#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KIRFunctionFingerprintTests {
    private final class RawIDs: @unchecked Sendable {
        var byName: [String: Int32] = [:]
    }

    private let rawIDs = RawIDs()

    private func fingerprints(_ source: String) throws -> [String: KIRFunctionFingerprint] {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        rawIDs.byName = [:]
        for case let .function(function) in module.arena.declarations {
            rawIDs.byName[ctx.interner.resolve(function.name)] = function.symbol.rawValue
        }
        return module.functionFingerprints(interner: ctx.interner, symbols: sema.symbols, types: sema.types)
    }

    private func hash(_ prints: [String: KIRFunctionFingerprint], _ name: String) throws -> String {
        let matches = prints.values.filter { $0.key.hasSuffix("|\(name)") || $0.key.contains("|\(name)(") }
        let match = try #require(matches.first, "no fingerprint for \(name) in \(prints.keys.sorted())")
        #expect(matches.count == 1, "ambiguous \(name): \(matches.map(\.key))")
        return match.hash
    }

    private let base = """
    fun helper(x: Int): Int = x + 1
    fun a(): Int = helper(10) * 2
    fun b(s: String): String = s
    """

    @Test
    func identicalSourceGivesIdenticalFingerprints() throws {
        let first = try fingerprints(base)
        let second = try fingerprints(base)
        #expect(first == second)
        #expect(!first.isEmpty)
    }

    @Test
    func insertingUnrelatedDeclarationsDoesNotChangeExistingFingerprints() throws {
        let before = try fingerprints(base)
        let rawBefore = rawIDs.byName
        let shifted = try fingerprints("""
        class Box<T>(val value: T) { fun get(): T = value }
        fun unrelated(f: (Int) -> String, n: Int): String = f(n)
        fun another(): Int = 1 + 2 + 3
        \(base)
        """)
        for name in ["helper", "a", "b"] {
            #expect(rawBefore[name] != rawIDs.byName[name], "\(name): raw SymbolID should have shifted")
            #expect(try hash(before, name) == hash(shifted, name), "\(name) must not depend on declaration order")
        }
        #expect(shifted.count > before.count)
    }

    @Test
    func genericClassMembersAreStableUnderUnrelatedInsertions() throws {
        let box = "class Box<T>(val value: T) { fun get(): T = value }\nfun use(b: Box<Int>): Int = b.get()"
        let before = try fingerprints(box)
        let after = try fingerprints("class Pair2<A, B>(val a: A, val b: B)\nfun noise(): Int = 1\n\(box)")
        for needle in [".get(", "|use"] {
            let lhs = try #require(before.values.first { $0.key.contains(needle) })
            let rhs = try #require(after.values.first { $0.key.contains(needle) })
            #expect(lhs.hash == rhs.hash, "\(needle) must not depend on declaration order")
            #expect(lhs.key == rhs.key)
        }
    }

    @Test
    func bodyEditChangesOnlyTheEditedFunction() throws {
        let before = try fingerprints(base)
        let after = try fingerprints(base.replacingOccurrences(of: "x + 1", with: "x + 2"))
        #expect(try hash(before, "helper") != hash(after, "helper"))
        #expect(try hash(before, "a") == hash(after, "a"))
        #expect(try hash(before, "b") == hash(after, "b"))
    }

    @Test
    func changingACalleeOrLiteralChangesTheCaller() throws {
        let before = try fingerprints(base)
        let literal = try fingerprints(base.replacingOccurrences(of: "helper(10)", with: "helper(11)"))
        #expect(try hash(before, "a") != hash(literal, "a"))

        let otherCallee = try fingerprints("""
        fun helper(x: Int): Int = x + 1
        fun helper2(x: Int): Int = x + 1
        fun a(): Int = helper2(10) * 2
        fun b(s: String): String = s
        """)
        #expect(try hash(before, "a") != hash(otherCallee, "a"))
    }

    @Test
    func recordsReferencesAndExcludesOwnParameters() throws {
        let prints = try fingerprints(base)
        let a = try #require(prints.values.first { $0.key.contains("|a") })
        #expect(a.references.contains { $0.contains("helper") })
        let helper = try #require(prints.values.first { $0.key.contains("|helper") })
        #expect(!helper.references.contains { $0.contains("|x") }, "parameter symbols are positional, not references")
    }

    @Test
    func overloadsWithTheSameNameGetDistinctKeys() throws {
        let prints = try fingerprints("""
        fun f(x: Int): Int = x
        fun f(x: String): String = x
        """)
        let keys = prints.values.map(\.key).filter { $0.contains("|f") }
        #expect(keys.count == 2)
        #expect(Set(keys).count == 2)
    }

    @Test
    func expressionAndLabelNormalizationUsesIndependentFirstAppearanceSeries() throws {
        func rendered(expressionOffset: Int32, labelOffset: Int32) throws -> (text: String, hash: String) {
            let (sema, symbols, types, interner) = makeSemaModule()
            let arena = KIRArena()
            if expressionOffset > 0 {
                for _ in 0 ..< expressionOffset {
                    _ = arena.appendExpr(.unit, type: types.unitType)
                }
            }
            let first = arena.appendExpr(.intLiteral(41), type: types.intType)
            let second = arena.appendExpr(.intLiteral(41), type: types.intType)
            let directArg = arena.appendTemporary(type: types.unitType)
            let directResult = arena.appendTemporary(type: types.unitType)
            let directThrown = arena.appendTemporary(type: types.unitType)
            let receiver = arena.appendTemporary(type: types.unitType)
            let virtualArg = arena.appendTemporary(type: types.unitType)
            let virtualResult = arena.appendTemporary(type: types.unitType)
            let virtualThrown = arena.appendTemporary(type: types.unitType)
            let directName = interner.intern("direct")
            let virtualName = interner.intern("virtual")
            let functionName = interner.intern("normalized")
            let functionSymbol = symbols.define(
                kind: .function,
                name: functionName,
                fqName: [functionName],
                declSite: nil,
                visibility: .public
            )
            let label = labelOffset
            let function = KIRFunction(
                symbol: functionSymbol,
                name: functionName,
                params: [],
                returnType: types.unitType,
                body: [
                    .jumpIfEqual(lhs: first, rhs: first, target: label),
                    .label(label),
                    .constValue(result: second, value: .intLiteral(41)),
                    .copy(from: first, to: .invalid),
                    .call(
                        callee: directName, arguments: [directArg, first, directArg],
                        result: directResult, canThrow: true, thrownResult: directThrown
                    ),
                    .virtualCall(
                        callee: virtualName, receiver: receiver, arguments: [virtualArg, directArg],
                        result: virtualResult, canThrow: true, thrownResult: virtualThrown,
                        dispatch: .vtable(slot: 3)
                    ),
                    .call(callee: directName, arguments: [], result: nil, canThrow: false),
                    .nonLocalReturn(nil, target: nil),
                    .returnValue(first),
                ],
                isSuspend: false,
                isInline: false
            )
            let canonicalizer = KIRCanonicalizer(arena: arena, interner: interner, symbols: symbols, types: types)
            var renderer = KIRCanonicalizer.FunctionRenderer(canonicalizer: canonicalizer, function: function)
            return (renderer.render(), canonicalizer.fingerprint(of: function).hash)
        }

        let original = try rendered(expressionOffset: 0, labelOffset: 0)
        let shifted = try rendered(expressionOffset: 1, labelOffset: 7)
        #expect(original.text == shifted.text)
        #expect(original.hash == shifted.hash)
        #expect(original.text.contains("jumpIfEqual r0,r0 -> L0"))
        #expect(original.text.contains("label L0"))
        #expect(original.text.contains("copy r0 -> r!"))
        #expect(original.text.contains("call direct sym=_ args=[r2:Unit,r0,r2] ret=r3:Unit canThrow=true thrown=r4:Unit super=false qsuper=_"))
        #expect(original.text.contains("virtualCall virtual sym=_ recv=r8:Unit args=[r5:Unit,r2] ret=r6:Unit canThrow=true thrown=r7:Unit dispatch=vtable[3]"))
        #expect(original.text.contains("call direct sym=_ args=[] ret=_ canThrow=false thrown=_ super=false qsuper=_"))
        #expect(original.text.contains("nonLocalReturn _ target=_"))
        #expect(original.text.contains("return r0"))
    }

    @Test
    func parameterAndReturnTypesAreIncluded() throws {
        let intVersion = try fingerprints("fun f(x: Int): Int = x")
        let longVersion = try fingerprints("fun f(x: Long): Long = x")
        #expect(try hash(intVersion, "f") != hash(longVersion, "f"))
    }
}

@Suite
struct KnownCompilerNamesFQNTests {

    @Test(arguments: [[], ["kotlin", "collections"], ["mypkg"], ["mypkg", "nested"], ["kotlin", "other"]])
    func mutableCollectionFamiliesRespectPackage(package: [String]) throws {
        let interner = StringInterner()
        let knownNames = KnownCompilerNames(interner: interner)
        for name in ["MutableSet", "HashSet", "LinkedHashSet", "MutableMap", "HashMap", "LinkedHashMap"] {
            let symbols = SymbolTable()
            let fqName = package.isEmpty ? [] : (package + [name]).map(interner.intern)
            let id = symbols.define(
                kind: .class, name: interner.intern(name), fqName: fqName,
                declSite: nil, visibility: .public, flags: []
            )
            let symbol = try #require(symbols.symbol(id))
            let isSet = name.hasSuffix("Set")
            let expected = package == ["kotlin", "collections"]
                || (package.isEmpty && (isSet || name == "MutableMap"))
            if isSet {
                #expect(knownNames.isMutableSetSymbol(symbol) == expected)
                #expect(knownNames.isSetLikeSymbol(symbol) == expected)
            } else {
                #expect(knownNames.isMutableMapSymbol(symbol) == expected)
                #expect(knownNames.isMapLikeSymbol(symbol) == expected)
            }
            if package.isEmpty {
                let rootID = symbols.define(
                    kind: .class, name: interner.intern(name), fqName: [interner.intern(name)],
                    declSite: nil, visibility: .public, flags: []
                )
                let rootSymbol = try #require(symbols.symbol(rootID))
                #expect(!knownNames.isMutableSetSymbol(rootSymbol))
                #expect(!knownNames.isMutableMapSymbol(rootSymbol))
            }
        }
    }

    @Test(arguments: ["SortedSet", "NavigableSet", "TreeSet", "SortedMap", "NavigableMap", "TreeMap"])
    func javaUtilMutableCollectionFamiliesRemainRecognized(name: String) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)
        let id = symbols.define(
            kind: .class, name: interner.intern(name),
            fqName: ["java", "util", name].map(interner.intern),
            declSite: nil, visibility: .public, flags: []
        )
        let symbol = try #require(symbols.symbol(id))
        if name.hasSuffix("Set") {
            #expect(knownNames.isMutableSetSymbol(symbol))
            #expect(knownNames.isSetLikeSymbol(symbol))
        } else {
            #expect(knownNames.isMutableMapSymbol(symbol))
            #expect(knownNames.isMapLikeSymbol(symbol))
        }
    }

    @Test func testIsSetLikeSymbolMatchesStdlibSetFQN() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)

        let stdlibSetSymbol = symbols.define(
            kind: .typeAlias,
            name: interner.intern("Set"),
            fqName: [interner.intern("kotlin"), interner.intern("collections"), interner.intern("Set")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let stdlibSetInfo = symbols.symbol(stdlibSetSymbol)!
        #expect(knownNames.isSetLikeSymbol(stdlibSetInfo),
                      "stdlib Set (kotlin.collections.Set) should be recognized as set-like")
    }

    @Test func testIsSetLikeSymbolMatchesStdlibMutableSetFQN() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)

        let stdlibMutableSetSymbol = symbols.define(
            kind: .typeAlias,
            name: interner.intern("MutableSet"),
            fqName: [interner.intern("kotlin"), interner.intern("collections"), interner.intern("MutableSet")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let stdlibMutableSetInfo = symbols.symbol(stdlibMutableSetSymbol)!
        #expect(knownNames.isSetLikeSymbol(stdlibMutableSetInfo),
                      "stdlib MutableSet (kotlin.collections.MutableSet) should be recognized as set-like")
    }

    @Test func testIsSetLikeSymbolRejectsUserDefinedSetWithNonStdlibFQN() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)

        let userSetSymbol = symbols.define(
            kind: .class,
            name: interner.intern("Set"),
            fqName: [interner.intern("com"), interner.intern("example"), interner.intern("Set")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let userSetInfo = symbols.symbol(userSetSymbol)!
        #expect(!(knownNames.isSetLikeSymbol(userSetInfo)),
                       "User-defined Set (com.example.Set) must NOT be recognized as stdlib set-like")
    }

    @Test func testIsSetLikeSymbolRejectsUserDefinedMutableSetWithNonStdlibFQN() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)

        let userMutableSetSymbol = symbols.define(
            kind: .class,
            name: interner.intern("MutableSet"),
            fqName: [interner.intern("com"), interner.intern("mylib"), interner.intern("MutableSet")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let userMutableSetInfo = symbols.symbol(userMutableSetSymbol)!
        #expect(!(knownNames.isSetLikeSymbol(userMutableSetInfo)),
                       "User-defined MutableSet (com.mylib.MutableSet) must NOT be recognized as stdlib set-like")
    }

    @Test func testIsSetLikeSymbolAllowsSyntheticSymbolWithoutFQN() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)

        let syntheticSetSymbol = symbols.define(
            kind: .typeAlias,
            name: interner.intern("Set"),
            fqName: [],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let syntheticSetInfo = symbols.symbol(syntheticSetSymbol)!
        #expect(knownNames.isSetLikeSymbol(syntheticSetInfo),
                      "Synthetic Set (no FQN) should still be recognized as set-like via fallback")
    }

    @Test(arguments: ["List", "MutableList"])
    func listLikeSymbolsRequireStdlibOrSyntheticIdentity(name: String) throws {
        let interner = StringInterner()
        let knownNames = KnownCompilerNames(interner: interner)

        let userSymbols = SymbolTable()
        let userID = userSymbols.define(
            kind: .class,
            name: interner.intern(name),
            fqName: [interner.intern(name)],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let userSymbol = try #require(userSymbols.symbol(userID))
        #expect(!knownNames.isConcreteListLikeSymbol(userSymbol))

        let stdlibSymbols = SymbolTable()
        let stdlibID = stdlibSymbols.define(
            kind: .class,
            name: interner.intern(name),
            fqName: ["kotlin", "collections", name].map(interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let stdlibSymbol = try #require(stdlibSymbols.symbol(stdlibID))
        #expect(knownNames.isConcreteListLikeSymbol(stdlibSymbol))

        let syntheticSymbols = SymbolTable()
        let syntheticID = syntheticSymbols.define(
            kind: .class,
            name: interner.intern(name),
            fqName: [],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let syntheticSymbol = try #require(syntheticSymbols.symbol(syntheticID))
        #expect(knownNames.isConcreteListLikeSymbol(syntheticSymbol))
    }

    @Test func testRegexConstructorWithUserDefinedSetDoesNotRouteToSetOverload() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let types = fixture.types
        let symbols = fixture.symbols
        types.symbolTable = symbols

        let knownNames = KnownCompilerNames(interner: interner)

        let userSetClassSymbol = symbols.define(
            kind: .class,
            name: interner.intern("Set"),
            fqName: [interner.intern("com"), interner.intern("example"), interner.intern("Set")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let userSetType = types.make(.classType(ClassType(
            classSymbol: userSetClassSymbol,
            args: [],
            nullability: .nonNull
        )))
        let stringType = types.stringType

        let regexCallee = interner.intern("Regex")
        let result = fixture.driver.callSupportLowerer.loweredRuntimeBuiltinCallee(
            for: regexCallee,
            argumentCount: 2,
            argumentTypes: [stringType, userSetType],
            interner: interner,
            types: types,
            knownNames: knownNames
        )

        #expect(
            result == KIRRuntimeFunction.regexCreateWithOption.name(in: interner),
            "Regex(String, user-defined-Set) should NOT route to kk_regex_create_with_options"
        )
    }

    @Test func testRegexConstructorWithStdlibSetRoutesToSetOverload() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let types = fixture.types
        let symbols = fixture.symbols
        types.symbolTable = symbols

        let knownNames = KnownCompilerNames(interner: interner)

        let stdlibSetClassSymbol = symbols.define(
            kind: .class,
            name: interner.intern("Set"),
            fqName: [interner.intern("kotlin"), interner.intern("collections"), interner.intern("Set")],
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let stdlibSetType = types.make(.classType(ClassType(
            classSymbol: stdlibSetClassSymbol,
            args: [],
            nullability: .nonNull
        )))
        let stringType = types.stringType

        let regexCallee = interner.intern("Regex")
        let result = fixture.driver.callSupportLowerer.loweredRuntimeBuiltinCallee(
            for: regexCallee,
            argumentCount: 2,
            argumentTypes: [stringType, stdlibSetType],
            interner: interner,
            types: types,
            knownNames: knownNames
        )

        #expect(
            result == KIRRuntimeFunction.regexCreateWithOptions.name(in: interner),
            "Regex(String, stdlib-Set) should route to kk_regex_create_with_options"
        )
    }

    @Test func testAtomicArrayClassesAreRuntimeFactorySymbols() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let knownNames = KnownCompilerNames(interner: interner)
        let names = [
            ["kotlin", "concurrent", "AtomicIntArray"],
            ["kotlin", "concurrent", "AtomicLongArray"],
            ["kotlin", "concurrent", "AtomicArray"],
            ["kotlin", "concurrent", "atomics", "AtomicIntArray"],
            ["kotlin", "concurrent", "atomics", "AtomicLongArray"],
            ["kotlin", "concurrent", "atomics", "AtomicArray"],
        ]
        for fqName in names {
            let interned = fqName.map(interner.intern)
            let symbol = symbols.define(
                kind: .class,
                name: interned.last!,
                fqName: interned,
                declSite: nil,
                visibility: .public,
                flags: []
            )
            let info = symbols.symbol(symbol)!
            #expect(
                knownNames.isAtomicScalarFactorySymbol(info),
                Comment(rawValue: fqName.joined(separator: ".") + " constructor must lower as a runtime factory")
            )
        }
    }
}
#endif
