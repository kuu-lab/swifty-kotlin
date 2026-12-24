@testable import CompilerBackend
import CompilerCore
import Testing

@Suite
struct ImportedGlobalReferenceCatalogTests {
    private func makeModule(
        base: Int32, interner: StringInterner, types: TypeSystem
    ) -> (KIRModule, Set<SymbolID>) {
        let arena = KIRArena()
        let load = SymbolID(rawValue: base)
        let store = SymbolID(rawValue: base + 1)
        let constant = SymbolID(rawValue: base + 2)
        let expression = SymbolID(rawValue: base + 3)
        let unreferenced = SymbolID(rawValue: base + 4)
        let callTarget = SymbolID(rawValue: base + 5)
        let result = arena.appendTemporary(type: types.intType)
        _ = arena.appendExpr(.symbolRef(expression))
        _ = arena.appendExpr(.symbolRef(load))
        _ = arena.appendExpr(.externSymbolAddress(interner.intern("unrelatedExternalAddress")))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: unreferenced, type: types.intType)))
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: base + 6), name: interner.intern("caller"),
            params: [], returnType: types.unitType,
            body: [
                .loadGlobal(result: result, symbol: load),
                .storeGlobal(value: result, symbol: store),
                .constValue(result: result, value: .symbolRef(constant)),
                .loadGlobal(result: result, symbol: load),
                .call(symbol: callTarget, callee: interner.intern("unrelated"), arguments: [],
                      result: nil, canThrow: false),
                .returnUnit,
            ], isSuspend: false, isInline: false
        )))
        return (KIRModule(files: [], arena: arena), [load, store, constant, expression])
    }

    @Test
    func discoveryIncludesEachOriginalReferenceFormAndDeduplicatesIDs() {
        let (module, expected) = makeModule(base: 100, interner: StringInterner(), types: TypeSystem())
        #expect(NativeEmitter.collectImportedGlobalReferenceCandidates(module: module) == expected)
    }

    @Test
    func eachEmitterUsesItsOwnModuleSnapshot() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let types = TypeSystem()
        let (first, firstExpected) = makeModule(base: 100, interner: interner, types: types)
        let (second, secondExpected) = makeModule(base: 200, interner: interner, types: types)
        func emitter(for module: KIRModule) -> NativeEmitter {
            NativeEmitter(
                target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
                module: module, interner: interner, typeSystem: types
            )
        }
        let firstEmitter = emitter(for: first)
        let secondEmitter = emitter(for: second)
        #expect(firstEmitter.importedGlobalReferenceCandidates == firstExpected)
        #expect(secondEmitter.importedGlobalReferenceCandidates == secondExpected)
        #expect(firstEmitter.importedGlobalReferenceCandidates.isDisjoint(with: secondEmitter.importedGlobalReferenceCandidates))
    }
}
