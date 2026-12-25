#if canImport(Testing)
import RuntimeABI
import Testing

@Suite
struct RuntimeABICanonicalIndexTests {
    @Test
    func canonicalIndexAndExternProjectionAgreeForEveryDeclaration() throws {
        let declarations = RuntimeABISpec.allFunctions
        try #require(Set(declarations.map(\.name)).count == declarations.count)
        #expect(RuntimeABISpec.byName.count == declarations.count)
        #expect(RuntimeABIExterns.allExterns == declarations.map(RuntimeABIExterns.ExternDecl.init(spec:)))
        for declaration in declarations {
            #expect(RuntimeABISpec.byName[declaration.name] == declaration)
            #expect(RuntimeABIExterns.externDecl(named: declaration.name) == RuntimeABIExterns.ExternDecl(spec: declaration))
        }
        #expect(RuntimeABISpec.byName[""] == nil)
        #expect(RuntimeABIExterns.externDecl(named: "") == nil)
    }
}
#endif
