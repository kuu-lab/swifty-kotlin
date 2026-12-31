@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ConditionalFunctionArgumentInferenceTests {
    @Test(arguments: ["extensionSource", "extensionArtifact", "memberSource", "memberArtifact",
                      "freeSource", "freeArtifact"])
    func mixedConditionalUsesOrdinarySiblingConstraint(mode: String) throws {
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
        let explicit = free ? "compose<Long,String>(b," : member ? "b.fold<String>(" : "b.fold<Long,String>("
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ConditionalFunctionOwners.kklib")
        let providerPath = "/virtual/conditional-function-owner.kt"
        let path = "/virtual/conditional-function-client.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "ConditionalFunctionOwners", emit: .library,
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
            fun mix(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun reverse(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) {a,b->a} else op)
            fun named(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)operation=if(flag) op else {a,b->a},initial="a")
            fun effectful(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(gate(flag)) op else {a,b->a})
            fun typedBoth(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a:String,b:Long->a})
            fun typedLocal(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any { val chosen:(String,Long)->String=if(flag) op else {a,b->a}; return \(ordinary)"a",chosen) }
            fun explicit(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(explicit)"a",if(flag) op else {a,b->a})
            fun bothValues(b:Bag<Long>,flag:Boolean,a:(String,Long)->String,c:(String,Long)->String):Any=\(ordinary)"a",if(flag) a else c)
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
        let expectedCallback = types.make(.functionType(FunctionType(
            params: [types.stringType, types.longType], returnType: types.stringType
        )))
        let calls = try ordinaryCalls(valid, path: path, free: free)
        try #require(calls.count == 8)
        var conditionalCount = 0
        for (index, call) in calls.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: call.id))
            #expect(binding.chosenCallee == owner)
            #expect(binding.substitutedTypeArguments == [types.longType, types.stringType])
            #expect(sema.bindings.exprType(for: call.id) == types.stringType)
            let expectedMapping: [Int: Int] = if index == 2 {
                free ? [0: 0, 1: 2, 2: 1] : [0: 1, 1: 0]
            } else {
                free ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]
            }
            #expect(binding.parameterMapping == expectedMapping)
            for argument in call.args {
                guard case let .ifExpr(condition, thenExpr, elseExpr?, _) = ast.arena.expr(argument.expr) else { continue }
                #expect(sema.bindings.exprType(for: condition) == types.booleanType)
                #expect(sema.bindings.exprType(for: argument.expr) == expectedCallback)
                #expect(sema.bindings.exprType(for: thenExpr) == expectedCallback)
                #expect(sema.bindings.exprType(for: elseExpr) == expectedCallback)
                conditionalCount += 1
            }
        }
        #expect(conditionalCount == 7)
        let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(valid.interner.intern)))
        let body = try findKIRFunctionBody(named: "effectful", in: try #require(valid.kir), interner: valid.interner)
        #expect(body.filter {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == gate
        }.count == 1)

        let invalid = context("""
            fun wrongValue(b:Bag<Long>,flag:Boolean,op:(String,String)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun wrongArity(b:Bag<Long>,flag:Boolean,op:(String)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            fun wrongResult(b:Bag<Long>,flag:Boolean,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->1})
            fun wrongCondition(b:Bag<Long>,flag:Int,op:(String,Long)->String):Any=\(ordinary)"a",if(flag) op else {a,b->a})
            """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badCalls = try ordinaryCalls(invalid, path: path, free: free)
        try #require(badCalls.count == 4)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        let expectedCodes = ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0473",
                             "KSWIFTK-TYPE-0001", "KSWIFTK-TYPE-0001"]
        for (index, call) in badCalls.enumerated() {
            let range = try #require(badAST.arena.exprRange(call.id))
            #expect(errors.filter { $0.primaryRange == range }.map(\.code) == [expectedCodes[index]])
            #expect(badSema.bindings.callBinding(for: call.id) == nil)
            #expect(badSema.bindings.exprType(for: call.id) == badSema.types.errorType)
        }
        // Existing receiverless/member paths additionally diagnose the
        // condition itself. Preserve that exact distinct baseline; extension
        // recovery already reports only its enclosing-call failure.
        let conditionErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0467" }
        #expect(conditionErrors.count == (free || member ? 1 : 0))
        if let error = conditionErrors.first,
           let conditional = badCalls.last?.args.first(where: {
               if case .ifExpr = badAST.arena.expr($0.expr) { return true }
               return false
           }),
           case let .ifExpr(condition, _, _, _) = badAST.arena.expr(conditional.expr) {
            #expect(error.primaryRange == badAST.arena.exprRange(condition))
        }
        #expect(errors.count == expectedCodes.count + conditionErrors.count)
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
