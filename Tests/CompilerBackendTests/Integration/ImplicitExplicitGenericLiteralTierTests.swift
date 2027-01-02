@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImplicitExplicitGenericLiteralTierTests {
    @Test(arguments: [false, true])
    func signedLiteralUsesOrdinaryExplicitGenericImportTier(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let artifact = dir.appendingPathComponent("LiteralGenericTier.kklib")
        let provider = """
            package provider
            class Box
            fun <T> Box.pick(value:T):Int=1
            """
        let alternate = """
            package alternate
            import provider.Box
            fun <T> Box.pick(value:T):String="ordinary"
            """
        try withTemporaryFiles(contents: [provider, alternate]) { paths in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "LiteralGenericTier", inputs: paths, outputPath: artifact.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            let compatible = [
                ("Int", "1"), ("Long", "1"), ("Byte", "127"),
                ("Short", "32767"), ("Long", "2147483648"), ("Byte", "-128"),
                ("Long", "1L"), ("Long", "2147483648L"),
            ]
            let overflow = [
                ("Byte", "128"), ("Short", "32768"), ("Int", "2147483648"),
                ("Int", "1L"), ("Byte", "1L"), ("Int", "2147483648L"),
            ]
            for (type, literal, invalidInput) in compatible.map({ ($0.0, $0.1, false) })
                + overflow.map({ ($0.0, $0.1, true) }) {
                for wrongResult in invalidInput ? [false] : [false, true] {
                    let result = wrongResult ? "Int" : "String"
                    let source = """
                        package provider
                        import alternate.pick
                        fun Box.target():\(result)=pick<\(type)>(\(literal))
                        """
                    try withTemporaryFile(contents: source) { input in
                        let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [input] : paths + [input],
                            searchPaths: imported ? [artifact.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                        try CompilerTestSupport.runSema(ctx)
                        let code: [String] = invalidInput ? ["KSWIFTK-TYPE-0001"]
                            : (wrongResult ? ["KSWIFTK-SEMA-0469"] : [])
                        #expect(ctx.errorDiagnostics.map(\.code) == code, "\(type)/\(literal): \(ctx.diagnostics.diagnostics)")
                        let sema = try #require(ctx.sema)
                        let ast = try #require(ctx.ast)
                        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                            guard case let .call(callee, _, _, range) = expr,
                                  ctx.sourceManager.path(of: range.start.file) == input,
                                  case let .nameRef(name, _) = ast.arena.expr(callee),
                                  ctx.interner.resolve(name) == "pick"
                            else { return nil }
                            return ExprID(rawValue: Int32(index))
                        }
                        try #require(calls.count == 1)
                        let call = calls[0]
                        if invalidInput {
                            #expect(sema.bindings.callBinding(for: call) == nil)
                            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                            return
                        }
                        let selected = try #require(sema.symbols.lookup(fqName: ["alternate", "pick"].map(ctx.interner.intern)))
                        let binding = try #require(sema.bindings.callBinding(for: call))
                        #expect(binding.chosenCallee == selected)
                        #expect(binding.substitutedTypeArguments.map(sema.types.renderType) == [type])
                        #expect(binding.parameterMapping == [0: 0])
                        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
                    }
                }
            }
        }
    }
}
