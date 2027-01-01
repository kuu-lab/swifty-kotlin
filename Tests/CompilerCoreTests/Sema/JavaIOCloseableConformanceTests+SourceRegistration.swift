@testable import CompilerCore
import Testing

extension JavaIOCloseableConformanceTests {
    @Test
    func sourceRegistrationPreservesExistingParentsAndSortsEachSetOnce() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let phase = DataFlowSemaPhase()
        func define(_ path: String, kind: SymbolKind = .interface, flags: SymbolFlags = []) -> SymbolID {
            let fqName = path.split(separator: ".").map { interner.intern(String($0)) }
            return symbols.define(
                kind: kind, name: fqName.last ?? .invalid, fqName: fqName,
                declSite: nil, visibility: .public, flags: flags
            )
        }
        let javaIO = define("java.io.Closeable", flags: .synthetic)
        let javaLang = define("java.lang.AutoCloseable", flags: .synthetic)
        let auto = define("kotlin.AutoCloseable")
        let io = define("kotlin.io.Closeable", flags: [.synthetic, .importedLibrary])
        let reader = define("java.io.Reader", kind: .class, flags: .synthetic)
        let writer = define("java.io.Writer", kind: .class)
        let existing = define("example.Other")
        symbols.setDirectSupertypes([existing, io], for: reader)
        let order = symbols.allSymbols().map(\.id)
        for _ in 0 ..< 2 {
            phase.initializeSourceBackedCloseableTypes(
                symbols: symbols, types: types, interner: interner, jvmSourceManager: nil
            )
            #expect(symbols.allSymbols().map(\.id) == order)
            #expect(types.closeableInterfaceSymbol == auto)
            #expect(types.ioCloseableInterfaceSymbol == io)
            #expect(symbols.directSupertypes(for: javaLang) == [auto])
            #expect(symbols.directSupertypes(for: javaIO) == [javaLang, io])
            #expect(symbols.directSupertypes(for: reader) == [javaIO, io, existing])
            #expect(symbols.directSupertypes(for: writer).isEmpty)
            let readerType = types.make(.classType(ClassType(classSymbol: reader, args: [], nullability: .nonNull)))
            let autoType = types.make(.classType(ClassType(classSymbol: auto, args: [], nullability: .nonNull)))
            #expect(types.isSubtype(readerType, autoType))
        }
    }
}
