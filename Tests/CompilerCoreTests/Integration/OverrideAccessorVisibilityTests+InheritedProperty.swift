@testable import CompilerCore
import Testing

extension OverrideAccessorVisibilityTests {
    @Test
    func inheritedVisibilityConsumesEachParentAndChildListBeforeReloading() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let name = interner.intern("value")
        func owner(_ text: String) -> SymbolID {
            let key = interner.intern(text)
            return symbols.define(
                kind: .class, name: key, fqName: [key], declSite: nil, visibility: .public, flags: []
            )
        }
        func property(_ parent: SymbolID, _ visibility: Visibility) throws -> SymbolID {
            let parentName = try #require(symbols.symbol(parent)?.name)
            let id = symbols.define(
                kind: .property, name: name, fqName: [parentName, name],
                declSite: nil, visibility: visibility, flags: []
            )
            symbols.setParentSymbol(parent, for: id)
            return id
        }

        let child = owner("Child"), left = owner("Left"), right = owner("Right"), root = owner("Root")
        let target = try property(child, .public)
        _ = try property(left, .private)
        let inherited = try property(right, .public)
        let base = try property(root, .protected)
        symbols.setDirectSupertypes([left, right], for: child)
        symbols.setDirectSupertypes([child], for: left)
        symbols.setDirectSupertypes([root], for: right)
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        var reads: [SymbolID] = []
        func resolve(_ modifiers: Modifiers?) -> Visibility? {
            reads.removeAll()
            return LeanParser.inheritedPropertyVisibility(of: target, symbols: symbols) { id in
                reads.append(id)
                guard id == inherited, let modifiers else { return nil }
                return PropertyDecl(range: range, name: name, modifiers: modifiers, type: nil)
            }
        }

        #expect(resolve(nil) == .public)
        #expect(reads == [inherited])
        #expect(resolve([.override]) == .protected)
        #expect(reads == [inherited, base])
        #expect(resolve([.override, .internal]) == .internal)
        #expect(reads == [inherited])
        symbols.setDirectSupertypes([left], for: child)
        #expect(resolve([.override]) == nil)
        #expect(reads.isEmpty)
    }
}
