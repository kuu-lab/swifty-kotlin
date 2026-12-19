@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCRootClassificationTests {
    @Test
    func referenceRepresentationMatchesTypeAndNullability() {
        let symbol = SymbolID(rawValue: 100)
        let type = TypeID(rawValue: 100)
        let types: [(TypeKind?, Bool)] = [
            (nil, true),
            (.error, false),
            (.unit, false),
            (.nullableUnit, false),
            (.platformUnit, false),
            (.nothing(.nullable), false),
            (.any(.nonNull), true),
            (.stringStruct(.nonNull), false),
            (.stringStruct(.nullable), false),
            (.primitive(.int, .nonNull), false),
            (.primitive(.int, .nullable), true),
            (.primitive(.int, .platformType), true),
            (.classType(ClassType(classSymbol: symbol)), true),
            (.typeParam(TypeParamType(symbol: symbol)), true),
            (.functionType(FunctionType(params: [], returnType: type)), true),
            (.intersection([type]), true),
            (.kClassType(KClassType(argument: type)), true),
        ]
        for (kind, expected) in types {
            #expect(LeanGCRootFramePlanner.isReferenceType(kind) == expected)
        }
    }

    @Test
    func declarationAndThreadLocalMetadataAvoidUnusedSymbolQueries() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 100)
        let declarations: [(TypeSystem?, TypeID, Bool, Bool)] = [
            (types, types.intType, false, false),
            (types, types.makeNullable(types.intType), false, true),
            (types, types.anyType, true, false),
            (nil, types.intType, false, true),
            (nil, types.intType, true, false),
        ]
        for (typeSystem, type, threadLocal, expected) in declarations {
            #expect(LeanGCRootFramePlanner.isGlobalRoot(
                declaredGlobal: KIRGlobal(symbol: symbol, type: type, isThreadLocal: threadLocal),
                typeSystem: typeSystem,
                importedThreadLocal: {
                    Issue.record("Declared global classification queried symbol annotations")
                    return true
                },
                importedKind: {
                    Issue.record("Declared global classification queried symbol kind")
                    return .property
                }
            ) == expected)
        }

        #expect(!LeanGCRootFramePlanner.isGlobalRoot(
            declaredGlobal: nil,
            typeSystem: types,
            importedThreadLocal: { true },
            importedKind: {
                Issue.record("Thread-local global classification queried symbol kind")
                return .property
            }
        ))
    }

    @Test
    func importedGlobalWithUnknownTypeUsesSymbolKind() {
        let kinds: [(SymbolKind?, Bool)] = [
            (.object, true), (.property, true), (.field, true), (.backingField, true),
            (.function, false), (.local, false), (.class, false), (nil, false),
        ]
        for (kind, expected) in kinds {
            #expect(LeanGCRootFramePlanner.isGlobalRoot(
                declaredGlobal: nil,
                typeSystem: nil,
                importedThreadLocal: { false },
                importedKind: { kind }
            ) == expected)
        }
    }

    @Test
    func llvmRegistersOnlyEligibleGlobalSlots() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let arena = KIRArena()
        let fixtures: [(String, TypeID?, Bool, Bool)] = [
            ("declaredReference", types.anyType, false, true),
            ("declaredPrimitive", types.intType, false, false),
            ("declaredBoxed", types.makeNullable(types.intType), false, true),
            ("declaredThreadLocal", types.anyType, true, false),
            ("importedField", nil, false, true),
            ("importedThreadLocal", nil, true, false),
        ]
        var declarations: [KIRDeclID] = []
        var body: [KIRInstruction] = []
        var loadedValues: [KIRExprID] = []
        for (name, type, threadLocal, _) in fixtures {
            let nameID = interner.intern(name)
            let symbol = symbols.define(
                kind: type == nil ? .field : .property, name: nameID,
                fqName: [nameID], declSite: nil, visibility: .public,
                flags: type == nil ? [.importedLibrary] : []
            )
            if let type {
                declarations.append(arena.appendDecl(.global(KIRGlobal(
                    symbol: symbol, type: type, isThreadLocal: threadLocal
                ))))
            } else if threadLocal {
                symbols.setAnnotations([
                    MetadataAnnotationRecord(annotationFQName: "kotlin.native.concurrent.ThreadLocal")
                ], for: symbol)
            }
            let result = arena.appendTemporary(type: types.intType)
            body.append(.loadGlobal(result: result, symbol: symbol))
            loadedValues.append(result)
        }
        body.append(.call(
            callee: interner.intern("observeLoadedGlobals"), arguments: loadedValues, result: nil, canThrow: false
        ))
        body.append(.returnUnit)
        declarations.append(arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 100), name: interner.intern("loadGlobalRoots"),
            params: [], returnType: types.unitType, body: body, isSuspend: false, isInline: false
        ))))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: optimization == 0 ? .O0 : .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("gc-root-classification-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types, symbols: symbols)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let registrations = ir.split(separator: "\n").filter { $0.contains("call i64 @kk_register_global_root(") }
        #expect(registrations.count == 3)
        for (name, _, _, expected) in fixtures {
            let global = "@kk_global_root_slot_\(name)"
            #expect(ir.contains(global))
            #expect(registrations.contains { $0.contains(global) } == expected)
        }
    }
}
