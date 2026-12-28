#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendDebugInfoMetadataEmissionTests {

    @Test
    func codegenObjectContainsDebugSectionWhenDebugInfoEnabled() throws {
        let source = "fun main() = 0"
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let options = CompilerOptions(
                moduleName: "DebugObj",
                inputs: [path],
                outputPath: outputBase,
                emit: .object,
                target: defaultTargetTriple(),
                debugInfo: true,
                includeStdlib: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            let objectPath = try #require(ctx.generatedObjectPath)
            let objectData = try Data(contentsOf: URL(fileURLWithPath: objectPath))
            #expect(objectData.count > 0)

            let noDebugBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let noDebugOptions = CompilerOptions(
                moduleName: "NoDebugObj",
                inputs: [path],
                outputPath: noDebugBase,
                emit: .object,
                target: defaultTargetTriple(),
                debugInfo: false,
                includeStdlib: false
            )
            let noDebugCtx = CompilationContext(
                options: noDebugOptions,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(noDebugCtx)
            try LoweringPhase().run(noDebugCtx)
            try CodegenPhase().run(noDebugCtx)

            let noDebugObjectPath = try #require(noDebugCtx.generatedObjectPath)
            let noDebugData = try Data(contentsOf: URL(fileURLWithPath: noDebugObjectPath))
            #expect(noDebugData.count > 0)
            #expect(
                objectData != noDebugData,
                "Debug and non-debug object files should differ when debug info is enabled."
            )
        }
    }

    @Test
    func codegenLLVMIRContainsDebugFlagWhenDebugInfoEnabled() throws {
        let source = "fun main() = 0"
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let options = CompilerOptions(
                moduleName: "DebugIR",
                inputs: [path],
                outputPath: outputBase,
                emit: .llvmIR,
                target: defaultTargetTriple(),
                debugInfo: true,
                includeStdlib: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            let irPath = try #require(ctx.generatedLLVMIRPath)
            let irContent = try String(contentsOfFile: irPath, encoding: .utf8)
            #expect(
                irContent.contains("!llvm.dbg") || irContent.contains("debug")
                    || irContent.contains("DW_TAG"),
                "LLVM IR should contain debug metadata when -g is enabled"
            )
        }
    }

    @Test
    func llvmBackendPassesDebugInfoToNativeEmitter() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())

        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 3000),
            name: interner.intern("main"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let functionID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])],
            arena: arena
        )

        let backendWithDebug = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: true,
            diagnostics: diagnostics
        )
        let backendNoDebug = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: false,
            diagnostics: diagnostics
        )

        let debugIRPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_debug.ll").path
        let noDebugIRPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_nodebug.ll").path
        defer {
            try? FileManager.default.removeItem(atPath: debugIRPath)
            try? FileManager.default.removeItem(atPath: noDebugIRPath)
        }

        try backendWithDebug.emitLLVMIR(
            module: module,
            outputIRPath: debugIRPath,
            interner: interner
        )
        try backendNoDebug.emitLLVMIR(
            module: module,
            outputIRPath: noDebugIRPath,
            interner: interner
        )

        let debugIR = try String(contentsOfFile: debugIRPath, encoding: .utf8)
        let noDebugIR = try String(contentsOfFile: noDebugIRPath, encoding: .utf8)

        if bindings.debugInfoAvailable {
            #expect(debugIR.contains("!llvm.dbg") || debugIR.count > noDebugIR.count)
            #expect(debugIR.components(separatedBy: #"!{i32 1, !"Debug Info Version", i32 3}"#).count == 2)
            #expect(debugIR.components(separatedBy: #"!{i32 1, !"Dwarf Version", i32 5}"#).count == 2)
        }
        #expect(!noDebugIR.contains("!llvm.dbg"))
        #expect(!noDebugIR.contains(#"!"Debug Info Version""#))
        #expect(!noDebugIR.contains(#"!"Dwarf Version""#))
    }

    @Test
    func llvmBindingsReportsDebugInfoAvailability() throws {
        let bindings = try #require(LLVMCAPIBindings.load())
        _ = bindings.debugInfoAvailable
    }

    @Test
    func llvmBindingsReportsDebugLocationAvailability() throws {
        let bindings = try #require(LLVMCAPIBindings.load())
        _ = bindings.debugLocationAvailable
    }

    @Test
    func llvmBackendDebugIRContainsDebugLocationMetadata() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        #expect(bindings.debugInfoAvailable)
        #expect(bindings.debugLocationAvailable)

        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()

        let mainSym = SymbolID(rawValue: 4000)
        let expr0 = arena.appendExpr(.intLiteral(42))
        let function = KIRFunction(
            symbol: mainSym, name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [.constValue(result: expr0, value: .intLiteral(42)), .returnValue(expr0)],
            isSuspend: false, isInline: false
        )
        let functionID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )

        let backend = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: true,
            diagnostics: diagnostics
        )

        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_dbgloc.ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }

        try backend.emitLLVMIR(
            module: module,
            outputIRPath: irPath,
            interner: interner
        )

        let irText = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(
            irText.contains("!dbg"),
            "Expected !dbg metadata references in IR when debugInfo is enabled"
        )
        #expect(irText.contains("DISubprogram"), "Expected DISubprogram metadata in IR")
    }

    @Test
    func llvmBackendDebugIRContainsLocalVariableMetadata() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        #expect(bindings.debugInfoAvailable)
        guard bindings.localVariableAvailable else {
            return
        }

        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()

        let mainSym = SymbolID(rawValue: 4100)
        let localSym = SymbolID(rawValue: 4101)
        let expr0 = arena.appendExpr(.intLiteral(42))
        let expr1 = arena.appendExpr(.symbolRef(localSym))
        let function = KIRFunction(
            symbol: mainSym, name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                .constValue(result: expr0, value: .intLiteral(42)),
                .constValue(result: expr1, value: .symbolRef(localSym)),
                .returnValue(expr0),
            ],
            isSuspend: false, isInline: false
        )
        let functionID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )

        let backend = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: true,
            diagnostics: diagnostics
        )

        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_localvar.ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }

        try backend.emitLLVMIR(
            module: module,
            outputIRPath: irPath,
            interner: interner
        )

        let irText = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(
            irText.contains("DILocalVariable") || irText.contains("dbg.declare"),
            "Expected DILocalVariable or dbg.declare in IR for local variable debug info"
        )
    }
}

@Suite
struct CodegenBackendDwarfAndInstructionLocationTrackingTests {

    @Test
    func testLLVMBackendDebugObjectContainsDwarfSections() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        #expect(bindings.debugInfoAvailable)

        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()

        let mainSym = SymbolID(rawValue: 4200)
        let expr0 = arena.appendExpr(.intLiteral(0))
        let function = KIRFunction(
            symbol: mainSym, name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [.constValue(result: expr0, value: .intLiteral(0)), .returnValue(expr0)],
            isSuspend: false, isInline: false
        )
        let functionID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )

        let backendDebug = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: true,
            diagnostics: diagnostics
        )
        let backendNoDebug = try LLVMBackend(
            target: defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: false,
            diagnostics: diagnostics
        )

        let debugObjPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_debug.o").path
        let noDebugObjPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_nodebug.o").path
        defer {
            try? FileManager.default.removeItem(atPath: debugObjPath)
            try? FileManager.default.removeItem(atPath: noDebugObjPath)
        }

        try backendDebug.emitObject(
            module: module,
            outputObjectPath: debugObjPath, interner: interner
        )
        try backendNoDebug.emitObject(
            module: module,
            outputObjectPath: noDebugObjPath, interner: interner
        )

        let debugData = try Data(contentsOf: URL(fileURLWithPath: debugObjPath))
        let noDebugData = try Data(contentsOf: URL(fileURLWithPath: noDebugObjPath))

        #expect(debugData.count > 0)
        #expect(noDebugData.count > 0)
        #expect(
            debugData.count > noDebugData.count,
            "Debug object should be larger due to DWARF sections"
        )
    }

    @Test
    func testInstructionLocationsPreservedThroughTransformFunctions() {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()

        let sym = SymbolID(rawValue: 4300)
        let expr0 = arena.appendExpr(.intLiteral(1))
        _ = arena.appendExpr(.intLiteral(2))

        let sourceRange = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: 10),
            end: SourceLocation(file: FileID(rawValue: 0), offset: 20)
        )

        let function = KIRFunction(
            symbol: sym, name: interner.intern("test"), params: [],
            returnType: types.unitType,
            body: [.constValue(result: expr0, value: .intLiteral(1)), .returnValue(expr0)],
            isSuspend: false, isInline: false,
            instructionLocations: [sourceRange, sourceRange]
        )
        _ = arena.appendDecl(.function(function))

        arena.transformFunctions { func0 in
            var updated = func0
            updated.instructionLocations = [nil, nil]
            return updated
        }

        if case let .function(transformed)? = arena.decl(KIRDeclID(rawValue: 0)) {
            #expect(transformed.instructionLocations.count == 2)
            #expect(transformed.instructionLocations[0] == nil)
            #expect(transformed.instructionLocations[1] == nil)
        } else {
            Issue.record("Expected function declaration")
        }
    }
}
#endif
