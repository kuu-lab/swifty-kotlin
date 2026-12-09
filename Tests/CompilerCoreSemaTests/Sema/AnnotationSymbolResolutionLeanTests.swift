@testable import CompilerCore
import Testing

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
