@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct SelectedOrdinaryArithmeticTests {
    private static let source = """
    fun kk_op_add(a: Int, b: Int): Int {
        if (a == 0) { val missing: Int? = null; return missing!! }
        return a - b
    }
    fun selected(): Int = kk_op_add(9, 2)
    fun selectedThrow(): Int = try { kk_op_add(0, 2) } catch (e: Throwable) { 99 }
    fun intrinsic(): Int = 9 + 2
    fun verify(ok: Boolean) { val matched: Boolean? = if (ok) true else null; matched!! }
    fun main() { verify(intrinsic() == 11); verify(selected() == 7); verify(selectedThrow() == 99) }
    """

    @Test
    func selectedOrdinaryBodyKeepsItsCallAndExceptionChannel() throws {
        try withTemporaryFile(contents: Self.source) { input in
            let context = makeCompilationContext(
                inputs: [input], moduleName: "SelectedOrdinaryArithmetic", emit: .llvmIR,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToLowering(context)
            try assertNoDiagnosticErrors(context)
            let kir = try #require(context.kir)
            let ordinary = try findKIRFunction(named: "kk_op_add", in: kir, interner: context.interner)
            let selected = try findKIRFunctionBody(named: "selected", in: kir, interner: context.interner)
            let selectedThrow = try findKIRFunctionBody(named: "selectedThrow", in: kir, interner: context.interner)
            let intrinsic = try findKIRFunctionBody(named: "intrinsic", in: kir, interner: context.interner)
            let ordinaryCall = try #require(kirCalls(to: ordinary.symbol, in: selected).first)
            let throwingCall = try #require(kirCalls(to: ordinary.symbol, in: selectedThrow).first)
            #expect(ordinaryCall.canThrow)
            #expect(throwingCall.canThrow)
            #expect(throwingCall.thrownResult != nil)
            let narrow = context.interner.intern("kk_int_narrow")
            #expect(!kirCalls(in: selected).contains { $0.callee == narrow })
            #expect(!kirCalls(in: selectedThrow).contains { $0.callee == narrow })
            let raw = try #require(kirCalls(in: intrinsic).first {
                $0.callee == ordinary.name && $0.symbol == nil
            })
            #expect(!raw.canThrow)
            #expect(kirCalls(in: intrinsic).contains { $0.callee == narrow })

            try CodegenPhase().run(context)
            try assertNoDiagnosticErrors(context)
            let path = try #require(context.generatedLLVMIRPath)
            defer { try? FileManager.default.removeItem(atPath: path) }
            let llvm = try String(contentsOfFile: path, encoding: .utf8)
            let lines = llvm.split(separator: "\n", omittingEmptySubsequences: false)
            func body(named name: String) throws -> String {
                let start = try #require(lines.firstIndex {
                    $0.hasPrefix("define ") && $0.contains("@kk_fn_\(name)_")
                })
                return lines[start...].prefix { $0 != "}" }.joined(separator: "\n")
            }
            let selectedLLVM = try body(named: "selected")
            let intrinsicLLVM = try body(named: "intrinsic")
            #expect(selectedLLVM.contains("call i64 @kk_fn_kk_op_add_"))
            #expect(!selectedLLVM.contains("add i64"))
            #expect(intrinsicLLVM.contains("add i64"))
        }
    }

    @Test
    func wasmSelectedRuntimeSpellingInvokesTheOrdinaryBody() throws {
        try withTemporaryFile(contents: Self.source) { input in
            let context = makeCompilationContext(
                inputs: [input], moduleName: "SelectedOrdinaryArithmeticWasm", emit: .kirDump,
                includeStdlib: false, allowDefaultStdlibLibrary: false, target: .wasmWASI
            )
            try runToLowering(context)
            try assertNoDiagnosticErrors(context)
            let kir = try #require(context.kir)
            let sema = try #require(context.sema)
            let main = try findKIRFunction(named: "main", in: kir, interner: context.interner)
            let emission = try WasmEmitter().emitModule(
                module: kir, interner: context.interner, symbols: sema.symbols, types: sema.types,
                entrySymbol: main.symbol, target: .wasmWASI, diagnostics: context.diagnostics
            )
            #expect(emission.stubbedCallees.isEmpty)
            if let run = try WasmCodegenTests().runUnderNode(emission.bytes) {
                #expect(run.status == 0, "\(run.stderr)")
            }
        }
    }
}
