@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ConditionalIntegerArgumentInferenceTests {
    @Test(arguments: ["extensionSource", "extensionArtifact", "memberSource", "memberArtifact",
                      "freeSource", "freeArtifact"])
    func literalConditionalUsesOrdinarySiblingConstraint(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let free = mode.hasPrefix("free")
        let member = mode.hasPrefix("member")
        let provider = if free {
            """
            package provider
            class Bag<T>
            fun <T,R> compose(b:Bag<T>,initial:R,operation:(R,T)->R):R=initial
            """
        } else if member {
            """
            package provider
            class Bag<T> { fun <R> fold(initial:R,operation:(R,T)->R):R=initial }
            """
        } else {
            """
            package provider
            class Bag<T>
            fun <T,R> Bag<T>.fold(initial:R,operation:(R,T)->R):R=initial
            """
        }
        let ordinary = free ? "compose(b," : "b.fold("
        let explicit = free ? "compose<Long,Long>(b," : member ? "b.fold<Long>(" : "b.fold<Long,Long>("
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ConditionalOwners.kklib")
        let providerPath = "/virtual/conditional-integer-owner.kt"
        let path = "/virtual/conditional-integer-client.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "ConditionalOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ body: String) -> CompilationContext {
            let source = "package client\nimport provider.Bag\n"
                + (free ? "import provider.compose\n" : member ? "" : "import provider.fold\n") + body
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let valid = context("""
            var hits:Int=0
            fun gate(flag:Boolean):Boolean { hits += 1; return flag }
            fun conditionalLong(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(flag) 0 else 1,op)
            fun conditionalByte(b:Bag<Long>,flag:Boolean,op:(Byte,Long)->Byte):Any=\(ordinary)if(flag) -1 else 127,op)
            fun named(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)operation=op,initial=if(flag) 0 else 1)
            fun effectful(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(gate(flag)) 0 else 1,op)
            fun literal(b:Bag<Long>,op:(Long,Long)->Long):Any=\(ordinary)0,op)
            fun mixedLiteral(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Any=\(ordinary)if(flag) 0 else 1L,op)
            fun explicit(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Long=\(explicit)if(flag) 0 else 1,op)
            fun local(b:Bag<Long>,flag:Boolean,op:(Long,Long)->Long):Long {
                val n:Long=if(flag) 0 else 1
                return \(ordinary)n,op)
            }
            fun computed(b:Bag<Long>,op:(Long,Long)->Long):Any=\(ordinary)1+2,op)
            fun select(n:Int):String="int"
            fun select(n:Long):Long=n
            fun defaultChoice(flag:Boolean):String=select(if(flag) 0 else 1)
            fun <T> identity(v:T):T=v
            fun defaultGeneric(flag:Boolean):Any=identity(if(flag) 0 else 1)
            """)
        try CompilerTestSupport.runToKIR(valid)
        try #require(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
        let sema = try #require(valid.sema)
        let ast = try #require(valid.ast)
        let types = sema.types
        let expectedOwner = free ? ["provider", "compose"] : member ? ["provider", "Bag", "fold"] : ["provider", "fold"]
        let owner = try #require(sema.symbols.lookup(fqName: expectedOwner.map(valid.interner.intern)))
        let symbol = try #require(sema.symbols.symbol(owner))
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        #expect(symbol.flags.contains(.importedLibrary) == imported)
        let expectedReturns = [types.longType, types.byteType, types.longType, types.longType,
                               types.longType, types.longType, types.longType, types.longType, types.longType]
        let calls = try ordinaryCalls(valid, path: path, free: free)
        try #require(calls.count == expectedReturns.count)
        var conditionalCount = 0
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call.id))
            let expected = expectedReturns[index]
            #expect(binding.chosenCallee == owner)
            #expect(binding.substitutedTypeArguments == [types.longType, expected])
            #expect(sema.bindings.exprType(for: call.id) == expected)
            let expectedMapping: [Int: Int] = if index == 2 {
                free ? [0: 0, 1: 2, 2: 1] : [0: 1, 1: 0]
            } else {
                free ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]
            }
            #expect(binding.parameterMapping == expectedMapping)
            for argument in call.args {
                guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(argument.expr) else { continue }
                #expect(sema.bindings.exprType(for: argument.expr) == expected)
                #expect(sema.bindings.exprType(for: thenExpr) == expected)
                #expect(sema.bindings.exprType(for: elseExpr) == expected)
                conditionalCount += 1
            }
        }
        #expect(conditionalCount == 6)
        let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(valid.interner.intern)))
        let body = try findKIRFunctionBody(named: "effectful", in: try #require(valid.kir), interner: valid.interner)
        #expect(body.filter {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == gate
        }.count == 1)

        var defaultCalls = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(id), valid.sourceManager.path(of: range.start.file) == path,
                  let selected = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            switch valid.interner.resolve(selected.name) {
            case "select":
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [types.intType])
                #expect(sema.bindings.exprType(for: id) == types.stringType)
                defaultCalls += 1
            case "identity":
                #expect(binding.substitutedTypeArguments == [types.intType])
                #expect(sema.bindings.exprType(for: id) == types.intType)
                defaultCalls += 1
            default:
                break
            }
        }
        #expect(defaultCalls == 2)

        let invalid = context("""
            fun variable(b:Bag<Long>,flag:Boolean,n:Int,op:(Long,Long)->Long):Any=\(ordinary)if(flag) n else 1,op)
            fun overflow(b:Bag<Long>,flag:Boolean,op:(Byte,Long)->Byte):Any=\(ordinary)if(flag) 128 else 0,op)
            """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badCalls = try ordinaryCalls(invalid, path: path, free: free)
        #expect(badCalls.count == 2)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-TYPE-0001", "KSWIFTK-TYPE-0001"])
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(badCalls.compactMap { badAST.arena.exprRange($0.id) }))
        for call in badCalls {
            #expect(badSema.bindings.callBinding(for: call.id) == nil)
            #expect(badSema.bindings.exprType(for: call.id) == badSema.types.errorType)
        }
    }

    private func ordinaryCalls(_ ctx: CompilationContext, path: String, free: Bool) throws -> [(id: ExprID, args: [CallArgument])] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expression in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path else { return nil }
            switch expression {
            case let .memberCall(_, name, _, args, _) where !free && ctx.interner.resolve(name) == "fold":
                return (id, args)
            case let .call(callee, _, args, _) where free:
                if case let .nameRef(name, _) = ast.arena.expr(callee), ctx.interner.resolve(name) == "compose" {
                    return (id, args)
                }
                return nil
            default:
                return nil
            }
        }.sorted { ast.arena.exprRange($0.id)!.start.offset < ast.arena.exprRange($1.id)!.start.offset }
    }
}
