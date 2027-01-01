@testable import CompilerCore
import Testing

extension AnnotationSymbolResolutionLeanTests {
    @Test
    func annotationQueriesKeepLexicalDepthAndShortCircuitOnSignedSymbols() {
        let interner = StringInterner()
        func path(_ name: String) -> [InternedString] {
            name.split(separator: ".").map { interner.intern(String($0)) }
        }
        let location = SourceLocation(file: .invalid, offset: 0)
        let alias = ImportDecl(
            range: SourceRange(start: location, end: location),
            path: path("foreign.Container"), alias: interner.intern("Alias"), isWildcard: false
        )
        let file = ASTFile(
            fileID: .invalid, packageFQName: path("client"), imports: [alias],
            topLevelDecls: [], scriptBody: []
        )
        var visited: [[InternedString]] = []
        let imported = path("foreign.Container.Mark")
        let selected = SymbolID(rawValue: -2)
        let result = LeanParser.resolveAnnotationSymbol(
            name: path("Alias.Mark"), in: file, owners: [path("client.Outer.Inner"), path("client.Sibling")],
            symbols: SymbolTable(), interner: interner, allowGlobalShortNameFallback: true,
            annotationClass: { candidate in
                visited.append(candidate)
                return candidate == imported ? selected : nil
            },
            globalShortName: { _ in
                Issue.record("A qualified alias match must end the search")
                return nil
            }
        )
        #expect(result == selected)
        #expect(visited == [
            path("client.Outer.Inner.Alias.Mark"), path("client.Outer.Alias.Mark"),
            path("client.Sibling.Alias.Mark"), imported,
        ])
    }

    @Test(arguments: [false, true])
    func annotationDefaultsPrecedeOptionalGlobalLookup(allowGlobal: Bool) {
        let interner = StringInterner()
        let name = interner.intern("Mark")
        let file = ASTFile(
            fileID: .invalid, packageFQName: [interner.intern("client")], imports: [],
            topLevelDecls: [], scriptBody: []
        )
        let defaults = TypeCheckScopeBuilder().makeDefaultImportPackages(interner: interner)
        let expectedPaths = [file.packageFQName + [name]] + defaults.map { $0 + [name] }
        var visited: [[InternedString]] = []
        var global: [InternedString] = []
        let selected = SymbolID(rawValue: -1)
        let result = LeanParser.resolveAnnotationSymbol(
            name: [name], in: file, owners: [], symbols: SymbolTable(), interner: interner,
            allowGlobalShortNameFallback: allowGlobal,
            annotationClass: { candidate in
                visited.append(candidate)
                return nil
            },
            globalShortName: { shortName in
                #expect(visited == expectedPaths)
                global.append(shortName)
                return selected
            }
        )
        #expect(visited == expectedPaths)
        #expect(global == (allowGlobal ? [name] : []))
        #expect(result == (allowGlobal ? selected : nil))
    }
}
