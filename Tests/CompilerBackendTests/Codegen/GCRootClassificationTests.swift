@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct GCRootClassificationTests {

    @Test(arguments: [0, 2])
    func llvmRegistersOnlyEligibleGlobalSlots(optimization: Int) throws {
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
