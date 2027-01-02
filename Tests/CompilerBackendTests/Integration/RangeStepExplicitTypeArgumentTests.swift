@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeStepExplicitTypeArgumentTests {
    @Test(arguments: ["Int", "Long", "Char"], [false, true])
    func nongenericBootstrapStepRejectsExplicitTypeArguments(kind: String, safe: Bool) throws {
        let receiver = kind == "Long" ? "(1L..5L)" : (kind == "Char" ? "('a'..'e')" : "(1..5)")
        let argument = kind == "Long" ? "2L" : "2"
        let typeArgument = kind == "Long" ? "Long" : "Int"
        for explicit in [false, true] {
            let path = "/virtual/range-step-type-argument.kt"
            let source = "fun probe() = " + receiver + (safe ? "?." : ".")
                + "step" + (explicit ? "<\(typeArgument)>" : "") + "(\(argument))"
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try CompilerTestSupport.runSema(ctx)
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                switch expr {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard ctx.interner.resolve(name) == "step" else { return nil }
                    return ExprID(rawValue: Int32(index))
                default: return nil
                }
            }
            try #require(calls.count == 1)
            let call = calls[0]
            #expect(sema.bindings.callBinding(for: call) == nil)
            if explicit {
                #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                #expect(!sema.bindings.isRangeExpr(call))
            } else {
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                let carrier = kind == "Long" ? sema.types.longType : sema.types.intType
                #expect(sema.bindings.exprType(for: call) == (safe ? sema.types.makeNullable(carrier) : carrier))
                #expect(sema.bindings.isRangeExpr(call))
                #expect(sema.bindings.isCharRangeExpr(call) == (kind == "Char"))
            }
        }
    }

    @Test(arguments: [false, true])
    func actualGenericStepDeclarationsRemainApplicable(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = dir.appendingPathComponent("GenericStep.kklib")
        let provider = """
            package kotlin.ranges
            class IntRange { fun <T> step(amount:T):T=amount }
            class LongRange { fun <T> step(amount:T):T=amount }
            class CharRange
            fun <T> CharRange.step(amount:T):T=amount
            """
        let client = """
            package client
            import kotlin.ranges.IntRange
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.step
            fun a(r:IntRange):String=r.step<String>("ok")
            fun b(r:LongRange?):String?=r?.step<String>("ok")
            fun c(r:CharRange):String=r.step<String>("ok")
            fun d(r:CharRange?):String?=r?.step<String>("ok")
            """
        try withTemporaryFile(contents: provider) { producerPath in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "GenericStep", inputs: [producerPath], outputPath: library.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            for valid in [true, false] {
                let source = valid ? client : client.replacingOccurrences(of: "step<String>(\"ok\")", with: "step<String>(true)")
                try withTemporaryFile(contents: source) { input in
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [input] : [producerPath, input],
                        searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try CompilerTestSupport.runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let reads = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                        let id = ExprID(rawValue: Int32(index))
                        guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == input
                        else { return nil }
                        switch expr {
                        case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                            return ctx.interner.resolve(name) == "step" ? id : nil
                        default: return nil
                        }
                    }
                    try #require(reads.count == 4)
                    if !valid {
                        #expect(ctx.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-TYPE-0001", count: 4))
                        #expect(reads.allSatisfy { sema.bindings.callBinding(for: $0) == nil
                            && sema.bindings.exprType(for: $0) == sema.types.errorType })
                        return
                    }
                    try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    let expectedPaths = [
                        ["kotlin", "ranges", "IntRange", "step"],
                        ["kotlin", "ranges", "LongRange", "step"],
                        ["kotlin", "ranges", "step"],
                        ["kotlin", "ranges", "step"],
                    ]
                    for (index, read) in reads.enumerated() {
                        let expected = try #require(sema.symbols.lookup(fqName: expectedPaths[index].map(ctx.interner.intern)))
                        let binding = try #require(sema.bindings.callBinding(for: read))
                        #expect(binding.chosenCallee == expected)
                        #expect(binding.parameterMapping == [0: 0])
                        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                        #expect(sema.bindings.exprType(for: read) == (index.isMultiple(of: 2)
                            ? sema.types.stringType : sema.types.makeNullable(sema.types.stringType)))
                    }
                }
            }
        }
    }
}
