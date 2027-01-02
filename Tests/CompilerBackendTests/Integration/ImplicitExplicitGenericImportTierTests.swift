@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImplicitExplicitGenericImportTierTests {
    @Test(arguments: [false, true])
    func fixedExplicitGenericInputsUseOrdinaryImportTier(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let artifact = dir.appendingPathComponent("ExplicitGenericTier.kklib")
        let provider = """
            package provider
            class Box
            fun <T> Box.pick(value:T):Int=1
            fun <T,R> enter(receiver:T,block:T.()->R):R=receiver.block()
            fun <T> Box.arity(value:T):Int=1
            fun <T> Box.bound(value:T):Int=1
            fun <T> Box.label(value:T):Int=1
            class Inner
            fun <T> Inner.near(value:T):Int=2
            fun <T> Box.near(value:T):Int=1
            """
        let alternate = """
            package alternate
            import provider.Box
            fun <T> Box.pick(value:T):String="ordinary"
            fun <T,U> Box.arity(value:T):String="arity"
            fun <T:CharSequence> Box.bound(value:T):String="bound"
            fun <T> Box.label(other:T):String="label"
            fun <T> Box.near(value:T):String="near"
            """
        try withTemporaryFiles(contents: [provider, alternate]) { paths in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "ExplicitGenericTier", inputs: paths, outputPath: artifact.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            let rows: [(String, String, String, String, String, String, [String])] = [
                ("pick<Boolean>(true)", "pick", "alternate", "Box", "String", "Boolean", []),
                ("pick<Int>(x)", "pick", "alternate", "Box", "String", "Int", []),
                ("enter(b){pick<String>(\"x\")}", "pick", "alternate", "Box", "String", "String", []),
                ("pick<Boolean>(true)", "pick", "alternate", "Box", "Int", "Boolean", ["KSWIFTK-SEMA-0469"]),
                ("pick<Int>(x)", "pick", "alternate", "Box", "Int", "Int", ["KSWIFTK-SEMA-0469"]),
                ("enter(b){pick<String>(\"x\")}", "pick", "alternate", "Box", "Int", "String", ["KSWIFTK-SEMA-0469"]),
                ("arity<Boolean>(true)", "arity", "provider", "Box", "Int", "Boolean", []),
                ("bound<Boolean>(true)", "bound", "provider", "Box", "Int", "Boolean", []),
                ("label<Boolean>(value=true)", "label", "provider", "Box", "Int", "Boolean", []),
                ("enter(Inner()){near<Boolean>(true)}", "near", "provider", "Inner", "Int", "Boolean", []),
                ("pick<Int>(true)", "pick", "", "", "String", "", ["KSWIFTK-TYPE-0001"]),
            ]
            for (expression, name, owner, receiverName, result, argumentType, codes) in rows {
                let source = """
                    package provider
                    import alternate.\(name)
                    fun Box.target(x:Int,b:Box):\(result)=\(expression)
                    """
                try withTemporaryFile(contents: source) { input in
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [input] : paths + [input],
                        searchPaths: imported ? [artifact.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try CompilerTestSupport.runSema(ctx)
                    #expect(ctx.errorDiagnostics.map(\.code) == codes, "\(expression): \(ctx.diagnostics.diagnostics)")
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                        guard case let .call(callee, _, _, range) = expr,
                              ctx.sourceManager.path(of: range.start.file) == input,
                              case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                              ctx.interner.resolve(calleeName) == name
                        else { return nil }
                        return ExprID(rawValue: Int32(index))
                    }
                    try #require(calls.count == 1)
                    let call = calls[0]
                    if owner.isEmpty {
                        #expect(sema.bindings.callBinding(for: call) == nil)
                        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                        return
                    }
                    let receiver = try #require(sema.symbols.lookupNominal(fqName: ["provider", receiverName].map(ctx.interner.intern)))
                    let expected = try #require(sema.symbols.lookupAll(fqName: [owner, name].map(ctx.interner.intern)).first { candidate in
                        guard let type = sema.symbols.functionSignature(for: candidate)?.receiverType,
                              case let .classType(nominal) = sema.types.kind(of: type)
                        else { return false }
                        return nominal.classSymbol == receiver
                    })
                    let binding = try #require(sema.bindings.callBinding(for: call))
                    #expect(binding.chosenCallee == expected)
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(binding.substitutedTypeArguments.map(sema.types.renderType) == [argumentType])
                    #expect(sema.bindings.exprType(for: call) == (owner == "alternate" ? sema.types.stringType : sema.types.intType))
                }
            }
        }
    }
}
