@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct UseSiteProjectionConflictTests {
    private let declarations = """
    class Source<out T>
    class Sink<in T>
    class Box<T>
    typealias O<T> = Source<T>
    typealias I<T> = Box<T>
    typealias F<T> = (T) -> Unit
    typealias R<T> = () -> T
    typealias Both<T> = (T) -> T
    typealias Nested<T> = Source<Sink<T>>
    typealias Double<T> = Sink<Sink<T>>
    typealias NestInv<T> = Box<Source<T>>
    typealias Projected<T> = Box<out T>
    typealias Contra<T> = Box<in T>
    typealias FList<T> = (Box<T>) -> Unit
    typealias NestedFunction<T> = ((T) -> Unit) -> Unit
    typealias RFunction<T> = () -> ((T) -> Unit)
    """

    @Test(arguments: [
        "Source<in Int>", "Source<in Nothing>", "Sink<out Int>",
        "O<in Int>", "F<out Int>", "R<in Int>",
        "Both<out Int>", "Both<in Int>", "Nested<out Int>",
        "Double<out Int>", "NestInv<in Int>", "Projected<in Int>",
        "Contra<out Int>", "NestedFunction<out Int>",
    ], [false, true])
    func rejectsConflictingProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        // Put the use first to exercise variance metadata for forward classes.
        let diagnostics = try semaDiagnosticsFromTemporarySource(use + "\n" + declarations)
        #expect(diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [
        "Source<out Int>", "Sink<in Int>", "Box<out Int>", "Box<in Int>",
        "Source<*>", "Sink<*>", "I<out Int>", "I<in Int>", "I<*>",
        "F<in Int>", "R<out Int>", "Double<in Int>", "Nested<in Int>",
        "NestInv<out Int>", "FList<out Int>", "FList<in Int>",
        "NestedFunction<in Int>", "RFunction<in Int>",
    ], [false, true])
    func preservesLegalProjection(type: String, local: Bool) throws {
        let use = local ? "fun use() { val value: \(type)? = null }" : "fun use(value: \(type)) {}"
        let diagnostics = try semaDiagnosticsFromTemporarySource(use + "\n" + declarations)
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        "typealias Broken<T> = Source<in T>\nclass Source<out T>",
        "typealias Forward<T> = Consumer<out T>\ntypealias Consumer<T> = (T) -> Unit",
    ])
    func rejectsUnusedInvalidAliasBeforeNormalization(source: String) throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource(source)
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
    }

    @Test(arguments: [("A", "out Int", true), ("out A", "in Int", false)])
    func distinguishesInnerOwnArguments(outer: String, argument: String, rejects: Bool) throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource("""
        class Outer<\(outer)> {
            inner class Inner<in B>
            private fun use(value: Inner<\(argument)>) {}
        }
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
    }

    @Test(.timeLimit(.minutes(1)))
    func sharedExpandedAliasDagIsBounded() throws {
        let (_, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("Pair")
        let pair = symbols.define(kind: .class, name: name, fqName: [name],
                                  declSite: nil, visibility: .public, flags: [])
        types.setNominalTypeParameterVariances([.invariant, .invariant], for: pair)
        var type = types.intType
        for _ in 0..<28 {
            type = types.make(.classType(ClassType(classSymbol: pair,
                                                 args: [.invariant(type), .invariant(type)],
                                                 nullability: .nonNull)))
        }
        let diagnostics = DiagnosticEngine()
        TypeProjectionValidator(symbols: symbols, types: types, interner: interner,
                                diagnostics: diagnostics, range: nil).validate(type: type)
        #expect(!diagnostics.hasError)
    }

    @Test(arguments: [
        ("Carrier<Source<in Int>>", true),
        ("Carrier<Source<out Int>>", false),
        ("Projected<in Int>", true),
    ])
    func validatesSupertypesBeforeAliasProjectionMerging(supertype: String, rejects: Bool) throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource("""
        interface Carrier<T>
        interface Source<out T>
        typealias Projected<T> = Carrier<out T>
        interface Subject : \(supertype)
        """)
        #expect(diagnostics.contains { $0.severity == .error } == rejects, "\(diagnostics)")
        if rejects {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" }, "\(diagnostics)")
        }
    }

    @Test
    func importAliasCanShadowBuiltinName() throws {
        let context = try semaContext(
            from: [
            "package custom\nclass Source<out T>",
            "package client\nimport custom.Source as Double\nfun use(value: Double<in Int>) {}",
        ],
            expecting: [.anySeverity("KSWIFTK-SEMA-PROJECTION-CONFLICT", atLeast: true)],
            includeStdlib: false
        )
        #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-PROJECTION-CONFLICT" },
                "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: ["unrelated", "client"])
    func invisibleClassifierDoesNotReplaceBuiltin(package: String) throws {
        let visibility = package == "client" ? "private " : ""
        try withTemporaryFiles(contents: [
            "package \(package)\n\(visibility)class Double<T>",
            "package client\nfun use(value: Double) {}",
        ]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }

    @Test(arguments: ["explicit", "wildcard", "root"])
    func builtinRetainsItsImportPriority(kind: String) throws {
        var sources: [String] = []
        let imports: String
        switch kind {
        case "explicit":
            sources.append("package client\nclass Double<T>")
            imports = "import kotlin.Double"
        case "wildcard":
            sources.append("package custom\nclass Double<T>")
            imports = "import custom.*"
        default:
            sources.append("class Double<T>")
            imports = ""
        }
        sources.append("package client\n\(imports)\nfun use(value: Double) {}")
        try withTemporaryFiles(contents: sources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let function = try #require(context.symbol("client.use"))
            #expect(sema.symbols.functionSignature(for: function)?.parameterTypes == [sema.types.doubleType])
        }
    }
}

extension UseSiteProjectionConflictTests {
    @Test(arguments: [0, 32, 128])
    func unusedAliasProjectionDiagnosticsKeepDeclarationOrderAmongUnrelatedSymbols(filler: Int) throws {
        let declarations = (0..<filler).map { "class Plain\($0) { fun value(): Int = 1 }" }.joined(separator: "\n")
        let first = "typealias First<T> = Producer<in T>"
        let second = "typealias Second<T> = Consumer<out T>"
        let source = """
        class Producer<out T>
        \(first)
        \(declarations)
        class Consumer<in T>
        typealias Legal<T> = Producer<out T>
        \(second)
        """
        let code = "KSWIFTK-SEMA-PROJECTION-CONFLICT"
        let context = try semaContext(from: source, expecting: [.error(code, count: 2)],
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let expectedOffsets = try [first, second].map { declaration in
            let range = try #require(source.range(of: declaration))
            return source[..<range.lowerBound].utf8.count
        }
        let errors = context.errorDiagnostics
        #expect(errors.map(\.code) == [code, code])
        #expect(errors.compactMap { $0.primaryRange?.start.offset } == expectedOffsets)
        #expect(errors.map(\.message) == [
            "Projection conflicts with the declaration-site variance of 'Producer'.",
            "Projection conflicts with the declaration-site variance of 'Consumer'.",
        ])
        let allAliases = sema.symbols.allSymbols().filter { $0.kind == .typeAlias }
        #expect(sema.symbols.symbolRecords(ofKind: .typeAlias).map(\.id) == allAliases.map(\.id))
    }

    @Test
    func aliasSubstitutionsPreserveDiagnosticCountAndOrder() throws {
        let source = """
        class Source<out T>
        class Box<T>
        typealias Leaf<T> = Box<out T>
        typealias Middle<T> = Leaf<in T>
        typealias Outer<T> = Middle<out T>

        fun conflict(value: Outer<in Source<in Int>>) {}
        fun star(value: Outer<*>) {}
        """
        let code = "KSWIFTK-SEMA-PROJECTION-CONFLICT"
        let aliasConflict = "Conflicting projections in typealias expansion."
        let declarationConflict = "Projection conflicts with the declaration-site variance of 'Source'."
        let context = try semaContext(
            from: source,
            expecting: [
                .error(code, containing: aliasConflict, count: 2),
                .error(code, containing: declarationConflict),
            ],
            includeStdlib: false
        )
        let errors = context.errorDiagnostics
        #expect(errors.map(\.message) == [aliasConflict, declarationConflict, aliasConflict])
        #expect(errors.compactMap(\.primaryRange).map { [$0.start.offset, $0.end.offset] }
            == [[64, 96], [133, 181], [133, 181]])
    }

}

extension UseSiteProjectionConflictTests {
    @Test
    func validationKeysPreserveSubstitutionOrderAndProjectionIdentity() {
        let first = SymbolID(rawValue: 2)
        let second = SymbolID(rawValue: 7)
        let type = TypeID(rawValue: 3)
        var forward: [SymbolID: TypeArg] = [:]
        forward[first] = .out(type)
        forward[second] = .star
        var reverse: [SymbolID: TypeArg] = [:]
        reverse[second] = .star
        reverse[first] = .out(type)
        let key = TypeArgumentValidationKey.substitutionKey(forward)
        #expect(key == TypeArgumentValidationKey.substitutionKey(reverse))
        #expect(key.map(\.symbol) == [first, second])
        #expect(key.map(\.argument) == [.out(type), .star])

        reverse[first] = .in(type)
        let changed = TypeArgumentValidationKey.substitutionKey(reverse)
        let uses: Set<TypeArgumentValidationKey.TypeUse> = [
            .init(type: type, substitutions: key),
            .init(type: type, substitutions: changed),
        ]
        #expect(uses.count == 2)
        let alias = TypeArgumentValidationKey.AliasUse(symbol: first, arguments: [.star], substitutions: key)
        let sameAlias = TypeArgumentValidationKey.AliasUse(
            symbol: first, arguments: [.star], substitutions: TypeArgumentValidationKey.substitutionKey(forward)
        )
        let otherAlias = TypeArgumentValidationKey.AliasUse(symbol: first, arguments: [.invariant(type)], substitutions: key)
        #expect(Set([alias, sameAlias, otherAlias]).count == 2)
    }
}

extension UseSiteProjectionConflictTests {
    @Test(arguments: [
        "Boolean", "Int", "Long", "UInt", "Double", "Char",
        "Boolean?", "Number", "Parent", "Parent?",
    ])
    func equalDeclaredProjectionIntervalAllowsInvariantReturn(bound: String) throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource("""
        open class Parent
        class Bounded<T : \(bound)>(val value: T)
        fun restore(value: Bounded<in \(bound)>): Bounded<\(bound)> = value
        """)
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        ("Boolean", "*", "Boolean"),
        ("Boolean", "out Boolean", "Boolean"),
        ("Number", "in Int", "Int"),
        ("Boolean?", "in Boolean", "Boolean"),
        ("Any?", "in Boolean", "Boolean"),
    ])
    func unequalDeclaredProjectionIntervalRejectsInvariantReturn(
        bound: String, projection: String, target: String
    ) throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource("""
        class Bounded<T : \(bound)>(val value: T)
        fun restore(value: Bounded<\(projection)>): Bounded<\(target)> = value
        """)
        let errors = diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0469"], "\(errors)")
    }

    @Test
    func dependentProjectionBoundDoesNotCollapseUnequalInterval() throws {
        let diagnostics = try semaDiagnosticsFromTemporarySource("""
        class Bounded<A, B : A>(val value: B)
        fun restore(value: Bounded<Number, in Int>): Bounded<Number, Int> = value
        """)
        let errors = diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0469"], "\(errors)")
    }

    @Test
    func collapsedProjectionConsultsImportedOwnerSlotNotSharedParameter() {
        let (_, symbols, types, interner) = makeSemaModule()
        types.symbolTable = symbols
        let binderName = interner.intern("T")
        let binder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: [binderName],
            declSite: nil, visibility: .public
        )
        symbols.setTypeParameterUpperBounds([types.booleanType], for: binder)

        func owner(_ name: String, bounds: [TypeID]?) -> SymbolID {
            let name = interner.intern(name)
            let result = symbols.define(
                kind: .class, name: name, fqName: [name], declSite: nil,
                visibility: .public, flags: [.importedLibrary]
            )
            types.setNominalTypeParameterSymbols([binder], for: result)
            types.setNominalTypeParameterVariances([.invariant], for: result)
            if let bounds {
                types.setNominalTypeParameterUpperBounds([bounds], for: result)
            }
            return result
        }
        func collapses(_ owner: SymbolID, _ bound: TypeID) -> Bool {
            types.isSubtype(
                types.make(.classType(ClassType(classSymbol: owner, args: [.in(bound)]))),
                types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(bound)])))
            )
        }
        let first = owner("First", bounds: [types.intType])
        let second = owner("Second", bounds: [types.booleanType])
        let absent = owner("Absent", bounds: nil)
        #expect(collapses(first, types.intType))
        #expect(!collapses(first, types.booleanType))
        #expect(collapses(second, types.booleanType))
        #expect(!collapses(second, types.intType))
        #expect(!collapses(absent, types.booleanType))

        let nullable = types.makeNullable(types.booleanType)
        #expect(collapses(owner("Nullable", bounds: [nullable]), nullable))
        let platform = types.withNullability(.platformType, for: types.booleanType)
        #expect(!collapses(owner("Platform", bounds: [platform]), platform))
        #expect(!collapses(owner("Unresolved", bounds: [types.errorType]), types.errorType))
        let dependent = types.make(.typeParam(TypeParamType(symbol: binder)))
        #expect(!collapses(owner("Dependent", bounds: [dependent]), dependent))

        let unresolvedNominals: [(String, SymbolFlags)] = [
            ("Synthetic", [.synthetic]),
            ("UnresolvedImport", [.synthetic, .importedLibrary]),
            ("NoDeclaration", []),
        ]
        for (name, flags) in unresolvedNominals {
            let symbolName = interner.intern(name)
            let symbol = symbols.define(
                kind: .class, name: symbolName, fqName: [symbolName], declSite: nil,
                visibility: .public, flags: flags
            )
            let bound = types.make(.classType(ClassType(classSymbol: symbol)))
            #expect(!collapses(owner(name + "Owner", bounds: [bound]), bound))
        }
    }

    @Test
    func collapsedProjectionRequiresActualAuthoredParameterOwner() throws {
        let context = try semaContext(from: """
        class First<T : Boolean>(val value: T)
        class Second<T : Boolean>(val value: T)
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let first = try #require(context.symbol("First"))
        let second = try #require(context.symbol("Second"))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: first).first)
        func collapses(_ owner: SymbolID) -> Bool {
            let bound = sema.types.booleanType
            return sema.types.isSubtype(
                sema.types.make(.classType(ClassType(classSymbol: owner, args: [.in(bound)]))),
                sema.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(bound)])))
            )
        }
        #expect(collapses(first))
        #expect(collapses(second))
        sema.symbols.setParentSymbol(second, for: parameter)
        #expect(!collapses(first))
        sema.symbols.setParentSymbol(first, for: parameter)
        #expect(collapses(first))
        // A malformed owner registration must not borrow an authored
        // parameter merely because its symbol and global bound exist.
        sema.types.setNominalTypeParameterSymbols([parameter], for: second)
        #expect(!collapses(first))
        #expect(!collapses(second))
    }
}

extension UseSiteProjectionConflictTests {
    @Test
    func equalProjectionIntervalUsesFreshIndependentNominalMetadata() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        func provider(_ module: String, package: String, bound: String) throws -> URL {
            let declaration = bound == "Parent" ? "open class Parent" : ""
            let context = try semaContext(from: """
            package \(package)
            \(declaration)
            class Bounded<T : \(bound)>(val value: T)
            """, moduleName: module, includeStdlib: false)
            let sema = try #require(context.sema)
            let encoder = MetadataEncoder()
            let records = encoder.buildRecords(
                symbols: sema.symbols, types: sema.types, moduleName: module,
                interner: context.interner, functionLinkNames: [:],
                includeSynthetic: false, includeSyntheticNominalAnchors: false
            )
            let metadata = encoder.serializeCompactIndexed(records)
            let record = try #require(MetadataDecoder().decode(metadata).first {
                $0.fqName == "\(package).Bounded"
            })
            try #require(record.typeParameterUpperBoundsSignatures.count == 1)
            try #require(record.typeParameterUpperBoundsSignatures[0].count == 1)
            let artifact = directory.appendingPathComponent("\(module).kklib")
            try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
            let target = context.options.target
            let manifest = """
            {"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"\(module)","kotlinLanguageVersion":"2.4.20","target":"\(target.arch)-\(target.vendor)-\(target.os)","metadata":"metadata.bin"}
            """
            try manifest.write(to: artifact.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            try metadata.write(to: artifact.appendingPathComponent("metadata.bin"))
            return artifact
        }
        let boolean = try provider("BooleanOwner", package: "first", bound: "Boolean")
        let integer = try provider("IntOwner", package: "second", bound: "Int")
        let nominal = try provider("NominalOwner", package: "third", bound: "Parent")
        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
        import first.Bounded as BooleanBound
        import second.Bounded as IntBound
        import third.Bounded as ParentBound
        import third.Parent
        fun restoreBoolean(value: BooleanBound<in Boolean>): BooleanBound<Boolean> = value
        fun restoreInt(value: IntBound<in Int>): IntBound<Int> = value
        fun restoreParent(value: ParentBound<in Parent>): ParentBound<Parent> = value
        """.write(to: consumer, atomically: true, encoding: .utf8)
        let context = makeCompilationContext(
            inputs: [consumer.path], searchPaths: [boolean.path, integer.path, nominal.path],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.errorDiagnostics)")
        let sema = try #require(context.sema)
        let parent = try #require(sema.symbols.lookupNominal(fqName: ["third", "Parent"].map(context.interner.intern)))
        #expect(sema.symbols.importedProjectProvider(for: parent) != nil)
        let parentType = sema.types.make(.classType(ClassType(classSymbol: parent)))
        for (pkg, bound) in [
            ("first", sema.types.booleanType), ("second", sema.types.intType), ("third", parentType),
        ] {
            let owner = try #require(sema.symbols.lookupNominal(fqName: [pkg, "Bounded"].map(context.interner.intern)))
            #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
        }
    }
}
