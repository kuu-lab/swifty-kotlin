#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite
struct NativePartitionGlobalPlanTests {
    @Test(arguments: [0, 512])
    func sharedGlobalPlanMatchesSerialDefinitionsAndDeclarations(noiseCount: Int) throws {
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
        symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.native.concurrent.ThreadLocal")], for: referenced)
        func define(_ name: String, kind: SymbolKind, imported: Bool = false) -> SymbolID {
            let interned = interner.intern(name)
            return symbols.define(kind: kind, name: interned, fqName: [package, interned],
                                  declSite: nil, visibility: .public, flags: imported ? [.importedLibrary] : [])
        }
        let initializer = define("initializer", kind: .function)
        let weakSourceObject = define("weakSourceObject", kind: .object)
        let initializedSourceObject = define("initializedSourceObject", kind: .object)
        symbols.setObjectInitializerSymbol(initializer, for: initializedSourceObject)
        let importedObject = define("importedObject", kind: .object, imported: true)
        symbols.setObjectInitializerSymbol(initializer, for: importedObject)
        let enumOwner = define("enumOwner", kind: .enumClass, imported: true)
        let weakEnumEntry = define("weakEnumEntry", kind: .field, imported: true)
        symbols.setParentSymbol(enumOwner, for: weakEnumEntry)
        let companionOwner = define("companionOwner", kind: .class)
        let weakCompanion = define("weakCompanion", kind: .object)
        symbols.setCompanionObjectSymbol(weakCompanion, for: companionOwner)
        symbols.setParentSymbol(companionOwner, for: weakCompanion)
        let sourceField = define("sourceField", kind: .field)
        let eligible = Set([imported, referenced, weakSourceObject, importedObject, weakEnumEntry, weakCompanion])
        let ineligible: [SymbolID] = [ordinary, initializedSourceObject, sourceField, SymbolID(rawValue: 900_000), .invalid]
        for symbol in Array(eligible) + ineligible {
            _ = arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        let noiseKinds: [SymbolKind] = [.local, .valueParameter, .function, .typeParameter]
        for index in 0 ..< noiseCount {
            let symbol = define("unrelatedLongGlobalLikeName\(index)", kind: noiseKinds[index % noiseKinds.count], imported: index.isMultiple(of: 2))
            _ = arena.appendExpr(.symbolRef(symbol), type: types.intType)
        }
        for (symbol, threadLocal) in [(ordinary, false), (privateSecond, true), (privateFirst, false), (imported, false)] {
            _ = arena.appendDecl(.global(KIRGlobal(symbol: symbol, type: types.intType, isThreadLocal: threadLocal)))
        }
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O0, debugInfo: false, bindings: bindings,
            module: KIRModule(files: [], arena: arena), interner: interner,
            moduleName: "GlobalPlan", typeSystem: types, symbols: symbols
        )
        let plan = emitter.makeGlobalDeclarationPlan()
        #expect(plan.declarations.count == 4)
        #expect(emitter.importedGlobalReferenceCandidates.count == eligible.count + ineligible.count + noiseCount)
        #expect(Set(plan.importedReferences.map(\.symbol)) == eligible)
        #expect(plan.importedReferences.map(\.slotName) == plan.importedReferences.map(\.slotName).sorted())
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
            #expect(Set(globalVariables.keys) == eligible.union([ordinary, privateFirst, privateSecond]))
            return try #require(bindings.printModule(module))
        }
        for definitions in [false, true] {
            let serial = try emit(plan: nil, definitions: definitions)
            #expect(try emit(plan: plan, definitions: definitions) == serial)
            #expect(try emit(plan: plan, definitions: definitions) == serial)
            #expect(serial.split(separator: "\n").contains { $0.contains("sample_referenced") && $0.contains("thread_local") })
            if definitions {
                for name in ["weakSourceObject", "weakEnumEntry", "weakCompanion"] {
                    #expect(serial.split(separator: "\n").contains { $0.contains("sample_\(name)") && $0.contains("weak") })
                }
            }
        }
    }
}
#endif
