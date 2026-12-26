@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct UnnamedInternalFunctionResolutionTests {

    @Test
    func unnamedSameArityCallSelectsTheExactCandidateInLLVM() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let intValue = arena.appendTemporary(type: types.intType)
        let stringValue = arena.appendTemporary(type: types.intType)
        let intCandidate = KIRFunction(
            symbol: SymbolID(rawValue: 6300),
            name: interner.intern("choose"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 6301), type: types.intType)],
            returnType: types.intType,
            body: [
                .constValue(result: intValue, value: .intLiteral(11)),
                .returnValue(intValue),
            ],
            isSuspend: false,
            isInline: false
        )
        let stringCandidate = KIRFunction(
            symbol: SymbolID(rawValue: 6310),
            name: interner.intern("choose"),
            params: [KIRParameter(symbol: SymbolID(rawValue: 6311), type: types.stringType)],
            returnType: types.intType,
            body: [
                .constValue(result: stringValue, value: .intLiteral(22)),
                .returnValue(stringValue),
            ],
            isSuspend: false,
            isInline: false
        )
        let argument = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.intType)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 6320),
            name: interner.intern("caller"),
            params: [],
            returnType: types.intType,
            body: [
                .constValue(result: argument, value: .intLiteral(3)),
                .call(
                    symbol: nil,
                    callee: interner.intern("choose"),
                    arguments: [argument],
                    result: result,
                    canThrow: false
                ),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let declarations = [intCandidate, stringCandidate, caller].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)],
            arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(),
            optLevel: .O0,
            debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("unnamed-internal-function-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let intFunctionName = CodegenSymbolSupport.cFunctionSymbol(for: intCandidate, interner: interner)
        let stringFunctionName = CodegenSymbolSupport.cFunctionSymbol(for: stringCandidate, interner: interner)
        let callerName = CodegenSymbolSupport.cFunctionSymbol(for: caller, interner: interner)
        let lines = ir.split(separator: "\n")
        let callerStart = try #require(lines.firstIndex {
            $0.hasPrefix("define ") && $0.contains("@\(callerName)(")
        })
        let callerEnd = try #require(lines[callerStart...].firstIndex(of: "}"))
        let calls = lines[callerStart..<callerEnd].filter { $0.contains(" call ") }

        #expect(calls.filter { $0.contains("@\(intFunctionName)(") }.count == 1)
        #expect(!calls.contains { $0.contains("@\(stringFunctionName)(") })
    }
}
