@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct DifferingNumericConditionalConstraintTests {
    @Test(arguments: ["source", "fresh", "reverseSource", "reverseFresh"])
    func candidateSpecificIntegerContextKeepsOrdinaryRanking(mode: String) throws {
        let imported = mode.lowercased().hasSuffix("fresh")
        let left = "fun <R> width(marker:Left, initial:R, first:(R)->R, second:(Byte)->Byte):String = \"left\""
        let right = "fun <R> width(marker:Right, initial:R, first:(Long)->Long, second:(R)->R):String = \"right\""
        let provider = "package provider\ninterface Left\ninterface Right\nclass Both:Left,Right\n"
            + (mode.hasPrefix("reverse") ? right + "\n" + left : left + "\n" + right)
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("WidthOwners.kklib")
        let providerPath = "/virtual/width-provider.kt"
        let path = "/virtual/width-consumer.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "WidthOwners", emit: .library,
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
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [], includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(("package client\nimport provider.*\n" + body).utf8))
            return ctx
        }
        func calls(_ ctx: CompilationContext) throws -> [(id: ExprID, args: [CallArgument])] {
            let ast = try #require(ctx.ast)
            return ast.arena.exprs.enumerated().compactMap { index, expr in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, args, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee),
                      ctx.interner.resolve(name) == "width" else { return nil }
                return (id, args)
            }.sorted { ast.arena.exprRange($0.id)!.start.offset < ast.arena.exprRange($1.id)!.start.offset }
        }
        let legal = context("""
        var hits:Int=0
        fun gate(flag:Boolean):Boolean { hits += 1; return flag }
        fun wide(marker:Left,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(flag) 0 else 1,first,second)
        fun narrow(marker:Right,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(flag) -1 else 1,first,second)
        fun named(marker:Right,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(second=second,initial=if(flag) 0 else 1,marker=marker,first=first)
        fun effectful(marker:Left,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(gate(flag)) 0 else 1,first,second)
        fun retry(marker:Right, flag:Boolean, first:(Long)->Long, second:(Byte)->Byte):String {
            var local:((Byte)->Byte)?=null
            local=second
            return width(second=local,initial=if(gate(flag)) 0 else 1,marker=if(flag) { local=null; marker } else marker,first=first)
        }
        """)
        try CompilerTestSupport.runSema(legal)
        let sema = try #require(legal.sema)
        let ast = try #require(legal.ast)
        let rows = try calls(legal)
        #expect(rows.count == 5)
        #expect(!legal.diagnostics.hasError, "\(legal.diagnostics.diagnostics)")
        let widths = [sema.types.longType, sema.types.byteType, sema.types.byteType, sema.types.longType, sema.types.byteType]
        let markers = ["Left", "Right", "Right", "Left", "Right"]
        var selectedByRow: [Int: SymbolID] = [:]
        for (index, row) in rows.enumerated() {
            let binding = sema.bindings.callBinding(for: row.id)
            #expect(binding != nil)
            guard let binding else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let firstParam = try #require(signature.parameterTypes.first)
            guard case let .classType(marker) = sema.types.kind(of: firstParam) else {
                Issue.record("Expected exact nominal marker"); continue
            }
            #expect(sema.symbols.symbol(marker.classSymbol)?.fqName.map(legal.interner.resolve) == ["provider", markers[index]])
            #expect(sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.importedLibrary) == imported)
            #expect(binding.parameterMapping == ((index == 2 || index == 4) ? [0: 3, 1: 1, 2: 0, 3: 2] : [0: 0, 1: 1, 2: 2, 3: 3]))
            #expect(binding.substitutedTypeArguments == [widths[index]])
            #expect(sema.bindings.exprType(for: row.id) == sema.types.stringType)
            #expect(sema.bindings.callableTarget(for: row.id) == .symbol(binding.chosenCallee))
            if index == 4 {
                let callback = row.args[0].expr
                let local = try #require(sema.bindings.identifierSymbol(for: callback))
                let storage = try #require(sema.symbols.propertyType(for: local))
                #expect(sema.types.nullability(of: storage) == .nullable)
                #expect(sema.bindings.exprType(for: callback) == sema.types.makeNonNullable(storage))
            }
            selectedByRow[index] = binding.chosenCallee
            let conditional = row.args[1].expr
            guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(conditional) else {
                Issue.record("Expected source conditional"); continue
            }
            for id in [conditional, thenExpr, elseExpr] {
                #expect(sema.bindings.exprType(for: id) == widths[index])
            }
        }
        if !legal.diagnostics.hasError {
            try BuildKIRPhase().run(legal)
            let kir = try #require(legal.kir)
            let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(legal.interner.intern)))
            for (index, name) in ["wide", "narrow", "named", "effectful", "retry"].enumerated() {
                let chosen = try #require(selectedByRow[index])
                let body = try findKIRFunctionBody(named: name, in: kir, interner: legal.interner)
                let targetCalls = body.compactMap { instruction -> [KIRExprID]? in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                          symbol == chosen else { return nil }
                    return args
                }
                #expect(targetCalls.count == 1)
                if let args = targetCalls.first {
                    #expect(args.count == 4)
                    if args.count == 4 { #expect(kir.arena.exprType(args[1]) == widths[index]) }
                }
                #expect(body.filter {
                    guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                    return symbol == gate
                }.count == (index >= 3 ? 1 : 0))
            }
        }
        let invalid = context("""
        fun ambiguous(marker:Both,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(flag) 0 else 1,first,second)
        fun overflow(marker:Right,flag:Boolean,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(flag) 128 else 0,first,second)
        fun fixed(marker:Left,flag:Boolean,n:Int,first:(Long)->Long,second:(Byte)->Byte):String =
            width(marker,if(flag) n else 1,first,second)
        fun retryBad(marker:Right, flag:Boolean, first:(Long)->Long, second:(Byte)->Byte):String {
            var local:((Byte)->Byte)?=null
            local=second
            return width(marker=if(flag) { local=null; marker } else marker,second=local,initial=if(flag) 0 else 1,first=first)
        }
        """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badRows = try calls(invalid)
        let errors = invalid.errorDiagnostics
        #expect(badRows.count == 4)
        #expect(errors.count == badRows.count, "\(errors)")
        for (index, row) in badRows.enumerated() {
            let associated = errors.filter { $0.primaryRange == badAST.arena.exprRange(row.id) }
            #expect(associated.count == 1)
            if index == 0 { #expect(associated.map(\.code) == ["KSWIFTK-SEMA-0003"]) }
            else { #expect(associated.allSatisfy { ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0473"].contains($0.code) }) }
            #expect(badSema.bindings.callBinding(for: row.id) == nil)
            #expect(badSema.bindings.callableTarget(for: row.id) == nil)
            #expect(badSema.bindings.exprType(for: row.id) == badSema.types.errorType)
        }
    }
}
