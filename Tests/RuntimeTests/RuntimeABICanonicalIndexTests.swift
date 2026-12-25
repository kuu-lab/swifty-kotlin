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

    @Test
    func nonThrowingCompilerOnlyNamesAreDisjointFromRegisteredRuntimeFunctions() throws {
        let compilerOnly = RuntimeABISpec.compilerInternalNonThrowingCalleeNames
        let registered = Set(RuntimeABISpec.allFunctions.map(\.name))
        let registeredNonThrowing = Set(RuntimeABISpec.allFunctions.filter { !$0.isThrowing }.map(\.name))
        #expect(compilerOnly.isDisjoint(with: registered))
        #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames == registeredNonThrowing.union(compilerOnly))

        for name in ["kk_op_dmul", "kk_op_uge", "kk_op_ugt", "kk_op_ule", "kk_op_ult"] {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(!spec.isThrowing)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
        for name in ["kk_op_add", "kk_op_mul", "kk_for_lowered"] {
            #expect(compilerOnly.contains(name))
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(name))
        }
    }
}
#endif
