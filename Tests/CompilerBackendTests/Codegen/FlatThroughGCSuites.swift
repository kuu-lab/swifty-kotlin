#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct FlatStringRuntimeDeclarationTests {
    @Test(arguments: ["__kk_locale_toString_flat", "kk_string_to_flat"], [true, false])
    func addressesAndCallsUseTheSamePointerReturn(calleeName: String, addressFirst: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let callee = interner.intern(calleeName)
        let handle = arena.appendExpr(.intLiteral(0), type: types.intType)
        let address = arena.appendExpr(.externSymbolAddress(callee), type: types.intType)
        let result = arena.appendExpr(.temporary(0), type: types.stringType)
        let addressInstruction = KIRInstruction.constValue(result: address, value: .externSymbolAddress(callee))
        let callInstruction = KIRInstruction.call(callee: callee, arguments: [handle], result: result, canThrow: false)
        let addressFunction = KIRFunction(
            symbol: SymbolID(rawValue: 1904),
            name: interner.intern(addressFirst ? "aAddress" : "bAddress"),
            params: [], returnType: types.unitType,
            body: [addressInstruction, .returnUnit],
            isSuspend: false, isInline: false
        )
        let callFunction = KIRFunction(
            symbol: SymbolID(rawValue: 1905),
            name: interner.intern(addressFirst ? "bCall" : "aCall"),
            params: [], returnType: types.unitType,
            body: [.constValue(result: handle, value: .intLiteral(0)), callInstruction, .returnUnit],
            isSuspend: false, isInline: false
        )
        let declarations = [addressFunction, callFunction].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O0, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("flat-string-declaration-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }
        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let runtimeDeclarations = ir.split(separator: "\n").filter {
            $0.hasPrefix("declare ") && $0.contains("@\(calleeName)(")
        }
        try #require(runtimeDeclarations.count == 1)
        // LLVM 14 uses typed pointers; newer LLVM uses opaque pointers and can
        // accept a mismatched call type, so object emission alone is insufficient.
        #expect(
            runtimeDeclarations[0].contains("declare ptr @\(calleeName)(i64, ptr, ptr, ptr)")
                || runtimeDeclarations[0].contains("declare i8* @\(calleeName)(i64, i64*, i64*, i64*)")
        )
        #expect(ir.contains("call ptr @\(calleeName)(") || ir.contains("call i8* @\(calleeName)("))
    }
}

@Suite
struct GCRootLivenessPlannerTests {
    @Test(arguments: [1, 63, 64, 65, 129])
    func blockRowsMatchInstructionLiveness(rootCount: Int) throws {
        let edges = [[1, 2], [2], [1, 3], [], [4]]
        let instructionEdges = [[1], [2, 4], [3], [4], [5], [2, 6], [], [7]]
        let starts = [0, 2, 4, 6, 7]
        let ends = [1, 3, 5, 6, 7]
        let uses = [[0, 64], [1], [63], [0, 128], [64], [1, 128], [128], [63, 64]]
            .map { $0.filter { $0 < rootCount } }
        let defs = [[0], [64], [128], [63], [1], [0], [], [63]]
            .map { $0.filter { $0 < rootCount } }
        let reference = try #require(LeanCoroutineLivenessPlanner.solve(
            successors: instructionEdges, uses: uses, defs: defs, variableCount: rootCount
        ))
        let packed = try #require(LeanGCRootLivenessPlanner.packedRows(
            rootCount: rootCount, blockStarts: starts, successors: edges, uses: uses, defs: defs
        ))
        let words = (rootCount + 63) / 64
        var expected = [UInt64](repeating: 0, count: starts.count * words * 2)
        for block in starts.indices {
            for bit in reference.liveIn[starts[block]] {
                expected[block * words + bit / 64] |= 1 << (bit % 64)
            }
            for bit in reference.liveOut[ends[block]] {
                expected[(starts.count + block) * words + bit / 64] |= 1 << (bit % 64)
            }
        }
        #expect(packed == expected)
    }

    @Test
    func backwardRingPropagatesAcrossMultipleWords() throws {
        // Reverse initial worklist order forces re-enqueueing through a cycle,
        // including across 64-bit packed-word boundaries.
        let blockCount = 257
        let starts = Array(0 ..< blockCount)
        let successors = starts.map { [$0 == 0 ? blockCount - 1 : $0 - 1] }
        var uses = Array(repeating: [Int](), count: blockCount)
        uses[0] = [0, 63, 64, 128]
        let defs = Array(repeating: [Int](), count: blockCount)
        let packed = try #require(LeanGCRootLivenessPlanner.packedRows(
            rootCount: 129, blockStarts: starts, successors: successors, uses: uses, defs: defs
        ))
        let row: [UInt64] = [(UInt64(1) << 63) | 1, 1, 1]
        #expect(packed == Array(repeating: row, count: blockCount * 2).flatMap { $0 })
    }

}
#endif
