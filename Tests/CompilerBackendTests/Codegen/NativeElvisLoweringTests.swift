@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct NativeElvisLoweringTests {
    @Test(arguments: [0, 2])
    func selectsAndBridgesNullableStringsAndErasedValues(optimization: Int) throws {
        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("native-elvis-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDirectory) }
        let output = workDirectory.appendingPathComponent("program").path
        let input = workDirectory.appendingPathComponent("main.kt").path
        try "fun main() {}".write(toFile: input, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "NativeElvis", inputs: [input], outputPath: output,
            emit: .executable, target: .hostDefault(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let ctx = CompilationContext(
            options: options, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(ctx)
        try assertNoDiagnosticErrors(ctx)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let types = sema.types
        let string = types.makeNullable(types.stringType)
        let erased = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 9900), nullability: .nullable)))
        let elvis = ctx.interner.intern("kk_op_elvis")
        let print = ctx.interner.intern("__kk_println_raw")
        var body: [KIRInstruction] = []

        func constant(_ value: KIRExprKind, type: TypeID) -> KIRExprID {
            let expr = module.arena.appendExpr(value, type: type)
            body.append(.constValue(result: expr, value: value))
            return expr
        }

        func emitElvis(_ lhs: KIRExprID, _ rhs: KIRExprID, resultType: TypeID) {
            let result = module.arena.appendTemporary(type: resultType)
            body.append(.call(callee: elvis, arguments: [lhs, rhs], result: result, canThrow: false))
            body.append(.call(callee: print, arguments: [result], result: nil, canThrow: false))
        }

        let left = KIRExprKind.stringLiteral(ctx.interner.intern("left"))
        let empty = KIRExprKind.stringLiteral(ctx.interner.intern(""))
        let fallback = KIRExprKind.stringLiteral(ctx.interner.intern("fallback"))
        for lhsType in [string, erased] {
            for rhsType in [string, erased] {
                for resultType in [string, erased] {
                    let rhs = constant(fallback, type: rhsType)
                    for lhs in [KIRExprKind.null, left, empty] {
                        emitElvis(constant(lhs, type: lhsType), rhs, resultType: resultType)
                    }
                    let lhsNull = constant(.null, type: lhsType)
                    let rhsNull = constant(.null, type: rhsType)
                    emitElvis(lhsNull, rhsNull, resultType: resultType)
                }
            }
        }

        let rawNullWithStringType = module.arena.appendExpr(.longLiteral(Int64.min), type: string)
        emitElvis(rawNullWithStringType, constant(fallback, type: string), resultType: string)
        body.append(.returnUnit)
        module.arena.transformFunctions { function in
            guard ctx.interner.resolve(function.name) == "main" else { return function }
            var main = function
            main.replaceBody(body, locations: Array(repeating: nil, count: body.count))
            return main
        }

        if optimization == 0 {
            let irPath = workDirectory.appendingPathComponent("program.ll").path
            let backend = try LLVMBackend(
                target: options.target, optLevel: .O0, debugInfo: false, diagnostics: ctx.diagnostics
            )
            try backend.emitLLVMIR(
                module: module, outputIRPath: irPath, interner: ctx.interner,
                typeSystem: types, symbols: sema.symbols
            )
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            #expect(ir.contains("select i1 %elvis_string_isnull_"))
            #expect(ir.contains("select i1 %elvis_isnull_"))
            #expect(ir.contains("string_bridge_data_elvis_"))
            #expect(ir.contains("string_raw_elvis_"))
            // The erased null sentinel must reach the aggregate bridge along
            // with its three output slots, regardless of the helper's name.
            #expect(ir.split(separator: "\n").contains { line in
                line.contains("%string_bridge_data_elvis_")
                    && line.contains(" = call ")
                    && line.contains("(i64 \(Int64.min),")
                    && line.contains("%string_bridge_length_elvis_")
                    && line.contains("%string_bridge_bytes_elvis_")
                    && line.contains("%string_bridge_hash_elvis_")
            })
            #expect(!ir.contains("call i64 @kk_op_elvis("))
        }

        try CodegenPhase().run(ctx)
        try assertNoDiagnosticErrors(ctx)
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == String(repeating: "fallback\nleft\n\nnull\n", count: 8) + "fallback\n")
    }
}
