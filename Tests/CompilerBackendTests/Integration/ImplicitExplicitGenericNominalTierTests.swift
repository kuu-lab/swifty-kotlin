@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImplicitExplicitGenericNominalTierTests {
    @Test(arguments: [false, true])
    func fixedNominalLocalsUseOrdinaryExplicitGenericImportTier(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let artifact = dir.appendingPathComponent("NominalGenericTier.kklib")
        let provider = """
            package provider
            class Box
            open class Arg
            class Child: Arg()
            fun <T> Box.pick(value:T):Int=1
            fun <T> Box.bound(value:T):Int=1
            fun <T> Box.arity(value:T):Int=1
            fun <T> Box.label(value:T):Int=1
            """
        let alternate = """
            package alternate
            import provider.Box
            import provider.Child
            fun <T> Box.pick(value:T):String="ordinary"
            fun <T: Child> Box.bound(value:T):String="bound"
            fun <T,U> Box.arity(value:T):String="arity"
            fun <T> Box.label(other:T):String="label"
            """
        let valid = """
            package provider
            import alternate.pick
            fun Box.direct(x:Arg):String=pick<Arg>(x)
            fun Box.subtype(x:Child):String=pick<Arg>(x)
            fun Box.local(x:Arg):String {
                val local:Arg=x
                return pick<Arg>(local)
            }
            fun Box.smart(x:Arg):String {
                if(x is Child) return pick<Child>(x)
                return "none"
            }
            """
        let wrongResult = """
            package provider
            import alternate.pick
            fun Box.direct(x:Arg):Int=pick<Arg>(x)
            fun Box.subtype(x:Child):Int=pick<Arg>(x)
            fun Box.local(x:Arg):Int {
                val local:Arg=x
                return pick<Arg>(local)
            }
            fun Box.smart(x:Arg):Int {
                if(x is Child) return pick<Child>(x)
                return 1
            }
            """
        let controls = """
            package provider
            import alternate.pick
            import alternate.bound
            import alternate.arity
            import alternate.label
            fun Box.boundControl(x:Arg):Int=bound<Arg>(x)
            fun Box.arityControl(x:Arg):Int=arity<Arg>(x)
            fun Box.labelControl(x:Arg):Int=label<Arg>(value=x)
            fun Box.shadow(x:Arg):Int {
                fun <T> pick(value:T):Int=2
                return pick<Arg>(x)
            }
            fun Box.nonExplicit(x:String):String=pick(x)
            """
        let incompatible = """
            package provider
            import alternate.pick
            fun Box.wrongArg(x:Arg)=pick<Child>(x)
            """
        try withTemporaryFiles(contents: [provider, alternate]) { paths in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "NominalGenericTier", inputs: paths, outputPath: artifact.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            for (source, codes, expectedNames) in [
                (valid, [], ["pick", "pick", "pick", "pick"]),
                (wrongResult, Array(repeating: "KSWIFTK-SEMA-0469", count: 4), ["pick", "pick", "pick", "pick"]),
                (controls, [], ["bound", "arity", "label", "pick", "pick"]),
                (incompatible, ["KSWIFTK-TYPE-0001"], ["pick"]),
            ] {
                try withTemporaryFile(contents: source) { input in
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [input] : paths + [input],
                        searchPaths: imported ? [artifact.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try CompilerTestSupport.runSema(ctx)
                    #expect(ctx.errorDiagnostics.map(\.code) == codes, "\(ctx.diagnostics.diagnostics)")
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, String)? in
                        guard case let .call(callee, _, _, range) = expr,
                              ctx.sourceManager.path(of: range.start.file) == input,
                              case let .nameRef(name, _) = ast.arena.expr(callee)
                        else { return nil }
                        let text = ctx.interner.resolve(name)
                        guard ["pick", "bound", "arity", "label"].contains(text) else { return nil }
                        return (ExprID(rawValue: Int32(index)), text)
                    }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
                    try #require(calls.map { $0.1 } == expectedNames)
                    let arg = try #require(sema.symbols.lookupNominal(fqName: ["provider", "Arg"].map(ctx.interner.intern)))
                    let child = try #require(sema.symbols.lookupNominal(fqName: ["provider", "Child"].map(ctx.interner.intern)))
                    let argType = sema.types.make(.classType(ClassType(classSymbol: arg, args: [], nullability: .nonNull)))
                    let childType = sema.types.make(.classType(ClassType(classSymbol: child, args: [], nullability: .nonNull)))
                    for (index, entry) in calls.enumerated() {
                        let (call, name) = entry
                        if source == incompatible {
                            #expect(sema.bindings.callBinding(for: call) == nil)
                            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                            #expect(ctx.errorDiagnostics.first?.primaryRange == ast.arena.exprRange(call))
                            continue
                        }
                        let binding = try #require(sema.bindings.callBinding(for: call))
                        let target = try #require(sema.symbols.symbol(binding.chosenCallee))
                        #expect(binding.parameterMapping == [0: 0])
                        if source == controls {
                            if index < 3 {
                                #expect(target.fqName.map(ctx.interner.resolve) == ["provider", name])
                            } else if index == 3 {
                                #expect(target.flags.contains(.localFunction))
                            } else {
                                #expect(target.fqName.map(ctx.interner.resolve) == ["alternate", "pick"])
                            }
                            #expect(sema.bindings.exprType(for: call) == (index == 4 ? sema.types.stringType : sema.types.intType))
                            #expect(binding.substitutedTypeArguments == [index == 4 ? sema.types.stringType : argType])
                        } else {
                            #expect(target.fqName.map(ctx.interner.resolve) == ["alternate", "pick"])
                            #expect(binding.substitutedTypeArguments == [index == 3 ? childType : argType])
                            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
                        }
                    }
                }
            }
        }
    }
}
