@testable import CompilerCore
import Testing

@Suite
struct ClassifierLookupLeanTests {
    private final class DeferredScope: BaseScope {
        var query: () -> [SymbolID] = { [] }

        override func deferredCandidates(for name: InternedString) -> [SymbolID] {
            query()
        }
    }

    @Test(arguments: [true, false])
    func firstLocalOrExplicitMatchStopsFurtherQueries(hasLocal: Bool) {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let ids = (0..<10).map { SymbolID(rawValue: Int32($0)) }
        var deferredQueries: [String] = []
        var filtered: [SymbolID] = []

        let defaults = DefaultImportScope(parent: nil, symbols: symbols) { _ in
            deferredQueries.append("default")
            return [ids[7]]
        }
        let star = WildcardImportScope(parent: defaults, symbols: symbols) { _ in
            deferredQueries.append("star")
            return [ids[8]]
        }
        let imports = ExplicitImportScope(parent: star, symbols: symbols)
        imports.insertWithAlias(ids[5], asName: name)
        imports.insertWithAlias(ids[6], asName: name)
        let file = FileScope(parent: imports, symbols: symbols)
        file.insertWithAlias(ids[4], asName: name)
        let local = DeferredScope(parent: file, symbols: symbols)
        local.insertWithAlias(ids[0], asName: name)
        local.query = {
            deferredQueries.append("local")
            return [ids[0], ids[2], ids[1]]
        }

        let result = local.lookupClassifier(name) { symbol in
            filtered.append(symbol)
            return symbol != ids[0] && (hasLocal || (symbol != ids[1] && symbol != ids[2]))
        }

        #expect(deferredQueries == ["local"])
        if hasLocal {
            #expect(filtered == [ids[0], ids[2], ids[1]])
            #expect(result == [ids[2], ids[1]])
        } else {
            #expect(filtered == [ids[0], ids[2], ids[1], ids[4], ids[5], ids[6]])
            #expect(result == [ids[5], ids[6]])
        }
    }

    enum WinningTier: CaseIterable {
        case file, builtin, star, defaultImport
    }

    @Test(arguments: WinningTier.allCases)
    func fallbackVisitsEveryScopeAndKeepsFirstMatchingTier(winningTier: WinningTier) {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let ids = (0..<12).map { SymbolID(rawValue: Int32($0)) }
        var queries: [String] = []
        var filtered: [SymbolID] = []

        let outerDefaults = DefaultImportScope(parent: nil, symbols: symbols) { _ in
            queries.append("outer default")
            return [ids[11]]
        }
        outerDefaults.isKotlinBuiltinClassifier = { _ in
            Issue.record("Only the first matching default scope should classify its candidates")
            return true
        }
        let defaults = DefaultImportScope(parent: outerDefaults, symbols: symbols) { _ in
            queries.append("default")
            return [ids[8], ids[7], ids[9], ids[6]]
        }
        defaults.isKotlinBuiltinClassifier = { symbol in
            queries.append("classify \(symbol.rawValue)")
            return (winningTier == .file || winningTier == .builtin) && (symbol == ids[8] || symbol == ids[9])
        }
        let emptyDefaults = DefaultImportScope(parent: defaults, symbols: symbols) { _ in
            queries.append("empty default")
            return [ids[0]]
        }
        let outerStar = WildcardImportScope(parent: emptyDefaults, symbols: symbols) { _ in
            queries.append("outer star")
            return [ids[5]]
        }
        let star = WildcardImportScope(parent: outerStar, symbols: symbols) { _ in
            queries.append("star")
            return [ids[4], ids[3]]
        }
        star.insertWithAlias(ids[3], asName: name)
        let imports = ExplicitImportScope(parent: star, symbols: symbols)
        imports.insertWithAlias(ids[0], asName: name)
        let package = PackageScope(parent: imports, symbols: symbols)
        package.insertWithAlias(ids[2], asName: name)
        let file = FileScope(parent: package, symbols: symbols)
        file.insertWithAlias(ids[1], asName: name)

        let result = file.lookupClassifier(name) { symbol in
            filtered.append(symbol)
            switch symbol.rawValue {
            case 0: return false
            case 1, 2: return winningTier == .file
            case 3, 4, 5: return winningTier != .defaultImport
            default: return true
            }
        }

        #expect(queries == [
            "star", "outer star", "empty default", "default",
            "classify 8", "classify 7", "classify 9", "classify 6", "outer default",
        ])
        #expect(filtered == [ids[1], ids[2], ids[0], ids[3], ids[4], ids[5], ids[0], ids[8], ids[7], ids[9], ids[6], ids[11]])
        switch winningTier {
        case .file: #expect(result == [ids[1]])
        case .builtin: #expect(result == [ids[8], ids[9]])
        case .star: #expect(result == [ids[3], ids[4]])
        case .defaultImport: #expect(result == [ids[8], ids[7], ids[9], ids[6]])
        }
    }

    @Test
    func lookupWithoutFileBoundaryTreatsImportsAsLocal() {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let id = SymbolID(rawValue: 0)
        let parent = DeferredScope(parent: nil, symbols: symbols)
        parent.query = {
            Issue.record("A match before the file boundary should stop further queries")
            return []
        }
        let defaults = DefaultImportScope(parent: parent, symbols: symbols) { _ in [id] }
        defaults.isKotlinBuiltinClassifier = { _ in
            Issue.record("A default import before the file boundary should be treated as a local")
            return false
        }

        #expect(defaults.lookupClassifier(name, matching: { _ in true }) == [id])
        #expect(FileScope(parent: nil, symbols: symbols).lookupClassifier(name, matching: { _ in true }).isEmpty)
    }
}
