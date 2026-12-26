#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct NativePartitionGlobalPlanTests {
    @Test
    func sharedGlobalPlanMatchesSerialDefinitionsAndDeclarations() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let arena = KIRArena()
        let package = interner.intern("sample")
        func property(_ name: String, imported: Bool = false, privateFile: FileID? = nil) -> SymbolID {
            let interned = interner.intern(name)
            let site = privateFile.map { SourceRange(
                start: SourceLocation(file: $0, offset: 0), end: SourceLocation(file: $0, offset: 1)
            ) }
            return symbols.define(kind: .property, name: interned, fqName: [package, interned],
                                  declSite: site, visibility: privateFile == nil ? .public : .private,
                                  flags: imported ? [.importedLibrary] : [], topLevelFileID: privateFile)
        }
        let ordinary = property("z")
        let privateFirst = property("private", privateFile: FileID(rawValue: 1))
        let privateSecond = property("private", privateFile: FileID(rawValue: 2))
        try #require(privateFirst != privateSecond)
        let imported = property("a", imported: true)
        let referenced = property("referenced", imported: true)
        for (symbol, threadLocal) in [(ordinary, false), (privateSecond, true), (privateFirst, false), (imported, false)] {
            _ = arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: types.intType, isThreadLocal: threadLocal)))
        }
        _ = arena.appendExpr(.symbolRef(referenced), type: types.intType)
        _ = arena.appendExpr(.symbolRef(imported), type: types.intType)
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner,
            moduleName: "GlobalPlan", typeSystem: types, symbols: symbols
        )
        let plan = emitter.makeGlobalDeclarationPlan()
        #expect(plan.declarations.count == 4)
        #expect(plan.importedReferences.count == 2)
        #expect(plan.declarations.map(\.slotName) == plan.declarations.map(\.slotName).sorted())
        #expect(Set(plan.declarations.map(\.slotName)).count == 4)
        func emit(plan: NativeEmitter.GlobalDeclarationPlan?, definitions: Bool) throws -> String {
            let context = try #require(bindings.createContext())
            defer { bindings.disposeContext(context) }
            let module = try #require(bindings.createModule(name: "GlobalPlan", context: context))
            defer { bindings.disposeModule(module) }
            let int64 = try #require(bindings.int64Type(context: context))
            var globalVariables = emitter.declareGlobals(
                llvmModule: module, int64Type: int64, emitDefinitions: definitions,
                definitionsUsedOnlyByOtherObjects: definitions, plan: plan
            )
            emitter.ensureImportedGlobalReferences(
                llvmModule: module, int64Type: int64, emitDefinitions: definitions,
                globalVariables: &globalVariables, plan: plan
            )
            #expect(Set(globalVariables.keys) == Set([ordinary, privateFirst, privateSecond, imported, referenced]))
            return try #require(bindings.printModule(module))
        }
        for definitions in [false, true] {
            let serial = try emit(plan: nil, definitions: definitions)
            #expect(try emit(plan: plan, definitions: definitions) == serial)
            #expect(try emit(plan: plan, definitions: definitions) == serial)
            #expect(serial.contains("thread_local"))
        }
    }
}
#endif
