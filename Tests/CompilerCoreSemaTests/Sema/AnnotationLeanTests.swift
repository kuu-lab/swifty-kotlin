#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AnnotationConstantLeanMigrationTests {
    private static let arrayFactories = """
        package kotlin
        fun <T> arrayOf(vararg elements: T): Array<T> = elements as Array<T>
        fun intArrayOf(vararg elements: Int): IntArray = elements
        """

    @Test
    func acceptsEnumClassLiteralsFactoriesAndFoldedValues() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            import kotlin.reflect.KClass
            enum class Direction { NORTH }
            const val OFFSET = 1 + 2
            annotation class Inner(val direction: Direction, val types: Array<KClass<*>>)
            annotation class Outer(
                val inner: Inner = Inner(Direction.NORTH, arrayOf(Direction::class)),
                val numbers: IntArray = intArrayOf(OFFSET, 4)
            )
            @Outer(Inner(Direction.NORTH, kotlin.arrayOf(String::class)), intArrayOf(OFFSET))
            class Tagged
            """], includeStdlib: false)
    }

    @Test
    func rejectsNonconstantElementsInsideAnnotationConstructors() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            fun runtimeValue(): Int = 1
            annotation class Inner(val numbers: IntArray)
            annotation class Outer(val inner: Inner = Inner(intArrayOf(0, runtimeValue())))
            @Outer(Inner(intArrayOf(0, runtimeValue(), 2))) class Tagged
            """], expecting: [
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "default values"),
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "arguments"),
            ], includeStdlib: false)
    }

    @Test
    func rejectsSameNamedArrayFactoryOutsideKotlinPackage() throws {
        _ = try semaContext(from: [Self.arrayFactories, """
            package example
            fun intArrayOf(vararg values: Int): IntArray = kotlin.intArrayOf(*values)
            annotation class Tag(val numbers: IntArray = example.intArrayOf(1))
            """], expecting: [
                .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "default values"),
            ], includeStdlib: false)
    }
}

@Suite
struct AnnotationSymbolResolutionLeanTests {
    @Test
    func qualifiedLookupWalksOwnersThenImportsThenAbsoluteName() {
        let fixture = Fixture()
        let current = fixture.define("client.Outer.Inner", kind: .class)
        let outer = fixture.define("client.Outer.Qual.Mark")
        let lexical = fixture.define("client.Second.Qual.Mark")
        let imported = fixture.define("foreign.Container.Mark")
        let samePackage = fixture.define("client.Qual.Mark")
        let wildcard = fixture.define("star.Qual.Mark")
        let absolute = fixture.define("Qual.Mark")
        let aliasImport = fixture.makeImport("foreign.Container", alias: "Qual")
        let wildcardImport = fixture.makeImport("star", wildcard: true)

        #expect(fixture.resolve(
            "Qual.Mark", imports: [wildcardImport, aliasImport],
            enclosing: current, lexical: ["client.Second"]
        ) == outer)
        #expect(fixture.resolve(
            "Qual.Mark", imports: [wildcardImport, aliasImport],
            enclosing: current, owner: "client.Other", lexical: ["client.Second"]
        ) == lexical)
        #expect(fixture.resolve("Qual.Mark", imports: [wildcardImport, aliasImport]) == imported)
        #expect(fixture.resolve("Qual.Mark", imports: [wildcardImport]) == samePackage)
        #expect(fixture.resolve("Qual.Mark", package: "other", imports: [wildcardImport]) == wildcard)
        #expect(fixture.resolve("Qual.Mark", package: "other", allowGlobal: false) == absolute)
        #expect(fixture.resolve("Absent.Mark", imports: [wildcardImport, aliasImport]) == nil)
    }

    @Test
    func aliasChainsRespectExpansionAndContinueAfterCycle() {
        let fixture = Fixture()
        let first = fixture.define("foreign.First", kind: .typeAlias)
        let second = fixture.define("foreign.Second", kind: .typeAlias)
        let cycle = fixture.define("loop.Cycle", kind: .typeAlias)
        let annotation = fixture.define("real.Annotation")
        let samePackage = fixture.define("client.Mark")
        let firstImport = fixture.makeImport("foreign.First", alias: "Mark")
        let cycleImport = fixture.makeImport("loop.Cycle", alias: "Mark")

        fixture.alias(first, to: second)
        fixture.alias(second, to: annotation)
        fixture.alias(cycle, to: cycle)

        #expect(fixture.resolve("Mark", imports: [cycleImport, firstImport]) == annotation)
        #expect(fixture.resolve("Mark", imports: [cycleImport]) == samePackage)
        #expect(fixture.resolve("Mark", imports: [cycleImport, firstImport], expandAliases: false) == cycle)
    }

    @Test
    func aMatchDoesNotMaterializeLaterAliasCandidates() {
        let fixture = Fixture()
        let winner = fixture.define("first.Mark")
        let late = fixture.define("second.Mark", kind: .typeAlias, flags: [.importedLibrary])
        let imports = [fixture.makeImport("first.Mark"), fixture.makeImport("second.Mark")]
        let table = fixture.symbols
        let type = fixture.types.make(.classType(ClassType(classSymbol: winner)))
        var loaded: [SymbolID] = []
        table.setLazyImportedMetadataLoader { symbol in
            loaded.append(symbol)
            table.setTypeAliasUnderlyingType(type, for: symbol)
        }
        defer { table.setLazyImportedMetadataLoader(nil) }

        #expect(fixture.resolve("Mark", imports: imports) == winner)
        #expect(loaded.isEmpty)
        #expect(fixture.resolve("Mark", imports: [imports[1]]) == winner)
        #expect(loaded == [late])
    }

    @Test
    func shortNameRecoveryPreservesPackageImportAndGlobalRestrictions() {
        let fixture = Fixture()
        fixture.define("memberPkg", kind: .package)
        let member = fixture.define("memberPkg.Mark")
        fixture.define("shadowed", kind: .package)
        let classifier = fixture.define("shadowed", kind: .class)
        let nested = fixture.define("shadowed.Mark")
        fixture.symbols.setParentSymbol(classifier, for: nested)

        #expect(fixture.resolve("Mark", imports: [fixture.makeImport("memberPkg")], allowGlobal: false) == member)
        #expect(fixture.resolve("Mark", imports: [fixture.makeImport("shadowed")], allowGlobal: false) == nil)
        #expect(fixture.resolve(
            "Mark", imports: [fixture.makeImport("shadowed", wildcard: true)], allowGlobal: false
        ) == nested)

        let nestedRecovery = fixture.define("shadowed.Recovery")
        fixture.symbols.setParentSymbol(classifier, for: nestedRecovery)
        let global = fixture.define("elsewhere.Recovery")
        #expect(fixture.resolve("Recovery") == global)
        #expect(fixture.resolve("Recovery", allowGlobal: false) == nil)
    }

    private struct Fixture {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        func path(_ name: String) -> [InternedString] {
            name.split(separator: ".").map { interner.intern(String($0)) }
        }

        @discardableResult
        func define(
            _ name: String, kind: SymbolKind = .annotationClass, flags: SymbolFlags = []
        ) -> SymbolID {
            let fqName = path(name)
            return symbols.define(
                kind: kind, name: fqName[fqName.count - 1], fqName: fqName, declSite: nil,
                visibility: .public, flags: flags
            )
        }

        func alias(_ source: SymbolID, to target: SymbolID) {
            symbols.setTypeAliasUnderlyingType(types.make(.classType(ClassType(classSymbol: target))), for: source)
        }

        func makeImport(_ name: String, alias: String? = nil, wildcard: Bool = false) -> ImportDecl {
            let location = SourceLocation(file: .invalid, offset: 0)
            return ImportDecl(
                range: SourceRange(start: location, end: location),
                path: path(name), alias: alias.map(interner.intern), isWildcard: wildcard
            )
        }

        func resolve(
            _ name: String,
            package: String = "client",
            imports: [ImportDecl] = [],
            enclosing: SymbolID? = nil,
            owner: String = "",
            lexical: [String] = [],
            allowGlobal: Bool = true,
            expandAliases: Bool = true
        ) -> SymbolID? {
            let file = ASTFile(
                fileID: .invalid, packageFQName: path(package), imports: imports, topLevelDecls: [], scriptBody: []
            )
            return resolveAnnotationSymbol(
                named: name, in: file, symbols: symbols, interner: interner, types: types,
                enclosingSymbol: enclosing, enclosingFQName: path(owner), lexicalEnclosingFQNames: lexical.map(path),
                allowGlobalShortNameFallback: allowGlobal, expandTypeAliases: expandAliases
            )
        }
    }
}

@Suite(.serialized)
struct AnnotationTypeArgumentPlanLeanMigrationTests {
    private func semaContext(for source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test
    func nominalAliasVarianceAndStarArgumentsArePlanned() throws {
        let source = """
        annotation class Marker<T>
        annotation class PairMarker<T, U>
        typealias Duplicated<T> = PairMarker<T, T>
        fun projected(x: @PairMarker<in Int, out String> Int): Int = 1
        fun aliasStar(x: @Duplicated<*> Int): Int = 2
        fun directStar(x: @Marker<*> Int): Int = 3
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        #expect(diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func nominalAndAliasArityUseTheirResolvedDeclarations() throws {
        let source = """
        annotation class PairMarker<T, U>
        typealias Duplicated<T> = PairMarker<T, T>
        fun nominal(x: @PairMarker<Int> Int) {}
        fun alias(x: @Duplicated<Int, String> Int) {}
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        #expect(diagnostics.count == 2, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics[0].message.contains("expected 2, got 1"))
        #expect(diagnostics[1].message.contains("expected 1, got 2"))
    }

    @Test
    func arityAndPerArgumentErrorsKeepSourceRangesAndOrder() throws {
        let source = """
        annotation class PairMarker<T, U>
        fun malformed(x: @PairMarker<in, String Missing, Int> Int) {}
        """
        let context = try semaContext(for: source)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0495" }
        let annotationStart = try #require(source.range(of: "@PairMarker<")?.lowerBound)
        let lessThanOffset = source[..<annotationStart].utf8.count + "@PairMarker".utf8.count
        let projectionOffset = try #require(source.range(of: "in, String")?.lowerBound).utf8Offset(in: source)
        let partialTypeOffset = try #require(source.range(of: "String Missing")?.lowerBound).utf8Offset(in: source)

        #expect(diagnostics.count == 3, "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.map { $0.primaryRange?.start.offset } == [lessThanOffset, projectionOffset, partialTypeOffset])
        #expect(diagnostics[0].message.contains("expected 2, got 3"))
        #expect(diagnostics[1].message.contains("Invalid type argument"))
        #expect(diagnostics[2].message.contains("Invalid type argument"))
    }
}

private extension String.Index {
    func utf8Offset(in source: String) -> Int {
        source[..<self].utf8.count
    }
}

@Suite
struct ExperimentalOptInMarkerNamesTests {
    @Test
    func preservesCaptureOrderAcrossArguments() {
        let values = [
            "[pkg.First::class, _Second :: class, pkg.First::class]",
            "99..Third.\u{85}::\u{3000}classFourth::classified",
            "\u{0}é𝄞Fifth::class, pkg.First::class; _second::class",
            "Unfinished",
            "::class",
        ]
        #expect(LeanParser.optInMarkerNames(in: values) == [
            "pkg.First", "_Second", "Third.", "Fourth", "Fifth", "_second",
        ])
    }

    @Test
    func agreesWithPreviousRegexOnCaptureBoundaries() throws {
        let regex = try NSRegularExpression(pattern: #"([A-Za-z_][A-Za-z0-9_\.]*)\s*::\s*class"#)
        let names = ["pkg.Marker", " _M0.", "42..Alias", "ÅMarker", "𝄞", "x-y", "ABC_9.T"]
        let gaps = [
            "", " ", "\t", "\n", "\r\n", "\u{000B}", "\u{000C}", "\u{0085}", "\u{00A0}",
            "\u{1680}", "\u{2000}", "\u{200A}", "\u{2028}", "\u{2029}", "\u{202F}",
            "\u{205F}", "\u{3000}", "\u{180E}", "\u{200B}", "\u{FEFF}",
        ]
        for name in names {
            for gap in gaps {
                for suffix in ["class", "classes", "Class", "clas"] {
                    let values = [
                        "(\(name)\(gap)::\(gap)\(suffix), Next::class\(name)::class)",
                        "\(name)::class, Next::class",
                        "Separate\(gap)", "::class",
                    ]
                    var seen: Set<String> = []
                    let expected = values.flatMap { value in
                        let nsValue = value as NSString
                        return regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length))
                            .map { nsValue.substring(with: $0.range(at: 1)) }
                    }.filter { seen.insert($0).inserted }
                    #expect(LeanParser.optInMarkerNames(in: values) == expected)
                }
            }
        }
        #expect(LeanParser.optInMarkerNames(in: []) == [])
        #expect(LeanParser.optInMarkerNames(in: ["", "", ""]) == [])
    }

    @Test
    func acceptsNamedOptInWithQualifiedMarker() throws {
        _ = try semaContext(from: """
        @ExperimentalVersionOverloading
        annotation class Versioned

        @RequiresOptIn
        annotation class Other

        @OptIn(markerClass = [Other::class, kotlin.ExperimentalVersionOverloading::class])
        @Versioned
        fun api() {}
        """, includeStdlib: false)
    }
}
#endif
