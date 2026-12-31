@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImplicitCallableReferenceTierTests {
    @Test(arguments: [false, true])
    func scalarNearerReceiverDoesNotHideApplicableOuterReference(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("ImplicitCallableReferenceTier.kklib")
        let providerPath = "/virtual/reference-tier-provider.kt"
        let provider = """
            package model
            class Outer
            class Inner
            fun Outer.pick(block:(Int)->Int):Int=block(3)
            fun Inner.pick(value:Int):Int=value
            fun Outer.reorder(value:Int, block:(Int)->Int):Int=block(value)
            fun Inner.reorder(value:Int, block:Int):Int=value+block
            fun <T,R> enter(receiver:T, block:T.()->R):R=receiver.block()
            fun Outer.nearer(block:(Int)->Int):Int=1
            fun Inner.nearer(block:(Int)->Int):Int=2
            fun Outer.anyValue(block:(Int)->Int):Int=1
            fun Inner.anyValue(block:Any):Int=2
            fun Outer.genericValue(block:(Int)->Int):Int=1
            fun <T> Inner.genericValue(block:T):Int=2
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "ImplicitCallableReferenceTier", emit: .library, outputPath: artifact.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(FileManager.default.fileExists(atPath: artifact.appendingPathComponent("metadata.bin").path))
        }
        let rows: [(String, String, String, [Int: Int])] = [
            ("pick(::double)", "pick", "Outer", [0: 0]),
            ("reorder(block=::double,value=4)", "reorder", "Outer", [0: 1, 1: 0]),
            ("pick(7)", "pick", "Inner", [0: 0]),
            ("pick { n -> n*2 }", "pick", "Outer", [0: 0]),
            ("nearer(::double)", "nearer", "Inner", [0: 0]),
            ("anyValue(::double)", "anyValue", "Inner", [0: 0]),
            ("genericValue(::double)", "genericValue", "Inner", [0: 0]),
        ]
        for (expression, name, owner, mapping) in rows + [("pick(::wrong)", "pick", "", [:])] {
            let path = "/virtual/reference-tier-client.kt"
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [artifact.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            let source = """
                package client
                import model.*
                fun double(x:Int):Int=x*2
                fun wrong(x:String):String=x
                fun Outer.target():Int=enter(Inner()) { \(expression) }
                """
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try CompilerTestSupport.runSema(ctx)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .call(callee, _, _, range) = expr,
                      ctx.sourceManager.path(of: range.start.file) == path,
                      case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                      ctx.interner.resolve(calleeName) == name
                else { return nil }
                return ExprID(rawValue: Int32(index))
            }
            try #require(calls.count == 1)
            let call = calls[0]
            if owner.isEmpty {
                // The outer function-valued parameter supplies an ordinary
                // callable-reference expectation; retain its specific diagnostic
                // as well as the enclosing call's argument mismatch.
                guard case let .call(_, _, arguments, callRange) = ast.arena.expr(call),
                      arguments.count == 1,
                      case let .callableRef(_, referenceName, _) = ast.arena.expr(arguments[0].expr),
                      ctx.interner.resolve(referenceName) == "wrong"
                else {
                    Issue.record("Expected the exact incompatible callable reference")
                    continue
                }
                let referenceRange = try #require(ast.arena.exprRange(arguments[0].expr))
                #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0473"])
                #expect(ctx.errorDiagnostics.map(\.primaryRange) == [referenceRange, callRange].map(Optional.some))
                #expect(sema.bindings.callBinding(for: call) == nil)
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                continue
            }
            try #require(!ctx.diagnostics.hasError, "\(expression): \(ctx.diagnostics.diagnostics)")
            let expectedOwner = try #require(sema.symbols.lookupNominal(fqName: ["model", owner].map(ctx.interner.intern)))
            let actual = try #require(sema.bindings.callBinding(for: call))
            let expected = try #require(sema.symbols.lookupAll(fqName: ["model", name].map(ctx.interner.intern)).first { candidate in
                guard let receiver = sema.symbols.functionSignature(for: candidate)?.receiverType,
                      case let .classType(type) = sema.types.kind(of: receiver)
                else { return false }
                return type.classSymbol == expectedOwner
            })
            #expect(actual.chosenCallee == expected)
            #expect(actual.parameterMapping == mapping)
            #expect(sema.symbols.isSourceBackedSymbol(expected))
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        }
    }
}
