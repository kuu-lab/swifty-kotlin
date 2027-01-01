@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct MutableNumericConditionalStorageTests {
    @Test(arguments: [false, true])
    func mutableFunctionStorageProvidesOnlyItsFixedSignature(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MutableOwners.kklib")
        let providerPath = "/virtual/mutable-numeric-provider.kt"
        let path = "/virtual/mutable-numeric-consumer.kt"
        let provider = """
        package provider
        interface Left
        interface Right
        class Both:Left,Right
        fun <R> choose(marker:Left, initial:R, op:(R)->R):String = "left"
        fun <R> choose(marker:Right, initial:R, op:(R)->R):String = "right"
        """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "MutableOwners", emit: .library,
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
                inputs: imported ? [path] : [providerPath, path], searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(("package client\nimport provider.*\n" + body).utf8))
            return ctx
        }
        func calls(_ ctx: CompilationContext) throws -> [(ExprID, [CallArgument])] {
            let ast = try #require(ctx.ast)
            return ast.arena.exprs.enumerated().compactMap { index, expr in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, args, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee), ctx.interner.resolve(name) == "choose" else { return nil }
                return (id, args)
            }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
        }
        let legal = context("""
        var hits:Int=0
        fun gate(flag:Boolean):Boolean { hits += 1; return flag }
        fun wide(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:(Long)->Long = fixed
            return choose(marker,if(flag) 0 else 1,local)
        }
        fun reassigned(marker:Right,flag:Boolean,fixed:(Byte)->Byte, other:(Byte)->Byte):String {
            var local:(Byte)->Byte = fixed
            local = other
            return choose(marker,if(flag) -1 else 1,local)
        }
        fun effectful(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:(Long)->Long = fixed
            return choose(marker,if(gate(flag)) 0 else 1,local)
        }
        """)
        try CompilerTestSupport.runSema(legal)
        let sema = try #require(legal.sema)
        let ast = try #require(legal.ast)
        let rows = try calls(legal)
        #expect(rows.count == 3)
        #expect(!legal.diagnostics.hasError, "\(legal.diagnostics.diagnostics)")
        let widths = [sema.types.longType, sema.types.byteType, sema.types.longType]
        var chosen: [Int:SymbolID] = [:]
        for (index, row) in rows.enumerated() {
            let selected = sema.bindings.callBinding(for: row.0)
            #expect(selected != nil)
            guard let selected else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: selected.chosenCallee))
            guard case let .classType(marker) = sema.types.kind(of: try #require(signature.parameterTypes.first)) else {
                Issue.record("Expected selected nominal marker"); continue
            }
            #expect(sema.symbols.symbol(marker.classSymbol)?.fqName.map(legal.interner.resolve) ==
                ["provider", index == 1 ? "Right" : "Left"])
            #expect(sema.symbols.symbol(selected.chosenCallee)?.flags.contains(.importedLibrary) == imported)
            #expect(selected.parameterMapping == [0:0, 1:1, 2:2])
            #expect(selected.substitutedTypeArguments == [widths[index]])
            #expect(sema.bindings.callableTarget(for: row.0) == .symbol(selected.chosenCallee))
            #expect(sema.bindings.exprType(for: row.0) == sema.types.stringType)
            chosen[index] = selected.chosenCallee
            let conditional = row.1[1].expr
            guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(conditional) else {
                Issue.record("Expected conditional"); continue
            }
            for id in [conditional, thenExpr, elseExpr] {
                #expect(sema.bindings.exprType(for: id) == widths[index])
            }
            let local = try #require(sema.bindings.identifierSymbol(for: row.1[2].expr))
            #expect(sema.symbols.propertyType(for: local) == sema.bindings.exprType(for: row.1[2].expr))
        }
        if !legal.diagnostics.hasError {
            try BuildKIRPhase().run(legal)
            let kir = try #require(legal.kir)
            let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(legal.interner.intern)))
            let body = try findKIRFunctionBody(named: "effectful", in: kir, interner: legal.interner)
            #expect(body.filter {
                guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                return symbol == gate
            }.count == 1)
            let selected = try #require(chosen[2])
            let call = body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction, symbol == selected else { return nil }
                return args
            }
            #expect(call.count == 1)
            if let args = call.first {
                #expect(args.count == 3)
                if args.count == 3 { #expect(kir.arena.exprType(args[1]) == sema.types.longType) }
            }
        }
        let invalid = context("""
        fun ambiguous(marker:Both,flag:Boolean,fixed:(Long)->Long):String {
            var local:(Long)->Long = fixed
            return choose(marker,if(flag) 0 else 1,local)
        }
        fun overflow(marker:Left,flag:Boolean,fixed:(Byte)->Byte):String {
            var local:(Byte)->Byte = fixed
            return choose(marker,if(flag) 128 else 0,local)
        }
        fun fixed(marker:Right,flag:Boolean,n:Int,op:(Long)->Long):String {
            var local:(Long)->Long = op
            return choose(marker,if(flag) n else 1,local)
        }
        """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badRows = try calls(invalid)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(badRows.count == 3)
        #expect(errors.count == 3)
        for (index,row) in badRows.enumerated() {
            let matched = errors.filter { $0.primaryRange == badAST.arena.exprRange(row.0) }
            #expect(matched.count == 1)
            if index == 0 { #expect(matched.map(\.code) == ["KSWIFTK-SEMA-0003"]) }
            else { #expect(matched.allSatisfy { ["KSWIFTK-TYPE-0001","KSWIFTK-SEMA-0473"].contains($0.code) }) }
            #expect(badSema.bindings.callBinding(for: row.0) == nil)
            #expect(badSema.bindings.callableTarget(for: row.0) == nil)
            #expect(badSema.bindings.exprType(for: row.0) == badSema.types.errorType)
        }
    }
}

extension MutableNumericConditionalStorageTests {
    @Test(arguments: [false, true], [false, true])
    func nullableFunctionStorageUsesStabilityAtEachArgument(imported: Bool, reverse: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MutableOwners.kklib")
        let providerPath = "/virtual/mutable-numeric-provider.kt"
        let path = "/virtual/mutable-numeric-consumer.kt"
        let left = "fun <R> choose(marker:Left, initial:R, op:(R)->R):String = \"left\""
        let right = "fun <R> choose(marker:Right, initial:R, op:(R)->R):String = \"right\""
        let provider = "package provider\ninterface Left\ninterface Right\nclass Both:Left,Right\n"
            + (reverse ? right + "\n" + left : left + "\n" + right)
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "MutableOwners", emit: .library,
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
                inputs: imported ? [path] : [providerPath, path], searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(("package client\nimport provider.*\n" + body).utf8))
            return ctx
        }
        func calls(_ ctx: CompilationContext) throws -> [(ExprID, [CallArgument])] {
            let ast = try #require(ctx.ast)
            return ast.arena.exprs.enumerated().compactMap { index, expr in
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                      case let .call(callee, _, args, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee), ctx.interner.resolve(name) == "choose" else { return nil }
                return (id, args)
            }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
        }
        let legal = context("""
        var hits:Int=0
        fun gate(flag:Boolean):Boolean { hits += 1; return flag }
        fun guarded(marker:Left, flag:Boolean, fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            if (local != null) return choose(marker,if(flag) 0 else 1,local)
            return "none"
        }
        fun guardedByte(marker:Right, flag:Boolean, fixed:((Byte)->Byte)?):String {
            var local:((Byte)->Byte)?=fixed
            if (local != null) return choose(marker,if(gate(flag)) -1 else 1,local)
            return "none"
        }
        fun immutableCast(marker:Right,flag:Boolean,fixed:(Long)->Long):String {
            var storage:Any=fixed
            if(storage is Function1<*,*>) {
                @Suppress("UNCHECKED_CAST") val typed=storage as (Long)->Long
                return choose(marker,if(flag) 0 else 1,typed)
            }
            return "none"
        }
        fun reassigned(marker: Left, flag: Boolean, first: ((Long)->Long)?, second:(Long)->Long):String {
            var local:((Long)->Long)?=first
            local=second
            return choose(marker,if(gate(flag)) 0 else 1,local)
        }
        fun preserved(marker:Left, flag:Boolean, fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            val change={local={x:Long -> x}}
            if(local != null) return choose(marker,if(flag) 0 else 1,local)
            return "none"
        }
        fun reversed(marker:Right, flag:Boolean, fixed:(Byte)->Byte):String {
            var local:((Byte)->Byte)?=null
            local = fixed
            return choose(op=local,marker=marker,initial=if(flag) -1 else 1)
        }
        fun later(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:((Long)->Long)?=null
            local = fixed
            return choose(op=local,marker=if(flag) { local=null; marker } else marker,initial=if(flag) 0 else 1)
        }
        fun shadow(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:((Long)->Long)?=null
            local = fixed
            return choose(if(flag) { var local:((Long)->Long)?=fixed; local=null; marker } else marker,if(flag) 0 else 1,local)
        }
        """)
        try CompilerTestSupport.runSema(legal)
        let sema = try #require(legal.sema)
        let ast = try #require(legal.ast)
        let rows = try calls(legal)
        let positional = [0: 0, 1: 1, 2: 2]
        let named = [0: 2, 1: 0, 2: 1]
        let expected: [(name: String, owner: String, width: TypeID, mapping: [Int: Int])] = [
            ("guarded", "Left", sema.types.longType, positional),
            ("guardedByte", "Right", sema.types.byteType, positional),
            ("immutableCast", "Right", sema.types.longType, positional),
            ("reassigned", "Left", sema.types.longType, positional),
            ("preserved", "Left", sema.types.longType, positional),
            ("reversed", "Right", sema.types.byteType, named),
            ("later", "Left", sema.types.longType, named),
            ("shadow", "Left", sema.types.longType, positional),
        ]
        #expect(rows.count == expected.count)
        #expect(!legal.diagnostics.hasError, "\(legal.diagnostics.diagnostics)")
        var chosen: [String: SymbolID] = [:]
        for (row, check) in zip(rows, expected) {
            let selected = sema.bindings.callBinding(for: row.0)
            #expect(selected != nil, "\(check.name)")
            guard let selected else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: selected.chosenCallee))
            guard case let .classType(marker) = sema.types.kind(of: try #require(signature.parameterTypes.first)) else {
                Issue.record("Expected selected nominal marker")
                continue
            }
            #expect(sema.symbols.symbol(marker.classSymbol)?.fqName.map(legal.interner.resolve) == ["provider", check.owner])
            #expect(sema.symbols.symbol(selected.chosenCallee)?.flags.contains(.importedLibrary) == imported)
            #expect(selected.parameterMapping == check.mapping)
            #expect(selected.substitutedTypeArguments == [check.width])
            #expect(sema.bindings.callableTarget(for: row.0) == .symbol(selected.chosenCallee))
            #expect(sema.bindings.exprType(for: row.0) == sema.types.stringType)
            chosen[check.name] = selected.chosenCallee
            let numericIndex = try #require(check.mapping.first { $0.value == 1 }?.key)
            let conditional = row.1[numericIndex].expr
            guard case let .ifExpr(_, thenExpr, elseExpr?, _) = ast.arena.expr(conditional) else {
                Issue.record("Expected conditional")
                continue
            }
            for id in [conditional, thenExpr, elseExpr] {
                #expect(sema.bindings.exprType(for: id) == check.width)
            }
            let localIndex = try #require(check.mapping.first { $0.value == 2 }?.key)
            let argument = row.1[localIndex].expr
            let local = try #require(sema.bindings.identifierSymbol(for: argument))
            let storage = try #require(sema.symbols.propertyType(for: local))
            let actual = try #require(sema.bindings.exprType(for: argument))
            #expect(sema.types.nullability(of: storage) == (check.name == "immutableCast" ? .nonNull : .nullable))
            #expect(sema.types.makeNonNullable(storage) == actual)
            #expect(sema.types.nullability(of: actual) == .nonNull)
        }
        if !legal.diagnostics.hasError {
            try BuildKIRPhase().run(legal)
            let kir = try #require(legal.kir)
            let gate = try #require(sema.symbols.lookup(fqName: ["client", "gate"].map(legal.interner.intern)))
            for check in expected {
                let body = try findKIRFunctionBody(named: check.name, in: kir, interner: legal.interner)
                #expect(body.filter {
                    guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                    return symbol == gate
                }.count == (["guardedByte", "reassigned"].contains(check.name) ? 1 : 0))
                let selected = try #require(chosen[check.name])
                let call = body.compactMap { instruction -> [KIRExprID]? in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction, symbol == selected else { return nil }
                    return args
                }
                #expect(call.count == 1)
                let args = try #require(call.first)
                try #require(args.count == 3)
                #expect(kir.arena.exprType(args[1]) == check.width)
            }
        }
        let invalid = context("""
        fun ambiguous(marker:Both, flag:Boolean, fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            if(local != null) return choose(marker,if(flag) 0 else 1,local)
            return "none"
        }
        fun overflow(marker:Right, flag:Boolean, fixed:((Byte)->Byte)?):String {
            var local:((Byte)->Byte)?=fixed
            if(local != null) return choose(marker,if(flag) 128 else 0,local)
            return "none"
        }
        fun wrongFixed(marker:Left, flag:Boolean, fixed:((Long)->Long)?, n:Int):String {
            var local:((Long)->Long)?=fixed
            if(local != null) return choose(marker,if(flag) n else 0,local)
            return "none"
        }
        fun clears(marker:Right, flag:Boolean, fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            if(local != null) {
                local=null
                return choose(marker,if(flag) 0 else 1,local)
            }
            return "none"
        }
        inline fun affect(marker:Left,f:()->Unit):Left { f(); return marker }
        fun unknown(marker:Left,f:()->Unit):Left { f(); return marker }
        fun earlier(marker: Left, flag: Boolean, fixed:(Long)->Long):String {
            var local:((Long)->Long)?=null
            local=fixed
            return choose(if(flag) { local=null; marker } else marker,if(flag) 0 else 1,local)
        }
        fun inlineWrite(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:((Long)->Long)?=null
            local=fixed
            return choose(affect(marker){local=null},if(flag) 0 else 1,local)
        }
        fun unknownWrite(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:((Long)->Long)?=null
            local=fixed
            return choose(unknown(marker){local=null},if(flag) 0 else 1,local)
        }
        fun capturedWrite(marker:Left,flag:Boolean,fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            var alias:((Long)->Long)?=fixed
            val change={local=alias}
            alias=null
            if(local!=null) return choose(marker,if(flag) 0 else 1,local)
            return "none"
        }
        fun lateRestore(marker:Left,flag:Boolean,fixed:(Long)->Long, initial:((Long)->Long)?):String {
            var local:((Long)->Long)?=initial
            return choose(op=local,marker=if(flag) { local=fixed; marker } else { local=fixed; marker },initial=if(flag) 0 else 1)
        }
        fun shadowed(marker:Left,flag:Boolean,fixed:(Long)->Long):String {
            var local:((Long)->Long)?=fixed
            if (flag) {
                var local:((Long)->Long)?=null
                return choose(marker,if(flag) 0 else 1,local)
            }
            return "none"
        }

        fun unguarded(marker:Left,flag:Boolean,fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            return choose(marker,if(flag) 0 else 1,local)
        }
        fun deferredNull(marker:Left,flag:Boolean,fixed:((Long)->Long)?):String {
            var local:((Long)->Long)?=fixed
            val change={local=null}
            if (local!=null) return choose(marker,if(flag) 0 else 1,local)
            return "none"
        }
        """)
        try CompilerTestSupport.runSema(invalid)
        let badSema = try #require(invalid.sema)
        let badAST = try #require(invalid.ast)
        let badRows = try calls(invalid)
        let errors = invalid.errorDiagnostics
        #expect(badRows.count == 12)
        #expect(errors.count == badRows.count, "\(errors)")
        for (index, row) in badRows.enumerated() {
            let matched = errors.filter { $0.primaryRange == badAST.arena.exprRange(row.0) }
            #expect(matched.count == 1)
            if index == 0 { #expect(matched.map(\.code) == ["KSWIFTK-SEMA-0003"]) }
            else if index == 3 { #expect(matched.map(\.code) == ["KSWIFTK-SEMA-0473"]) }
            else { #expect(matched.allSatisfy { ["KSWIFTK-TYPE-0001","KSWIFTK-SEMA-0473"].contains($0.code) }) }
            #expect(badSema.bindings.callBinding(for: row.0) == nil)
            #expect(badSema.bindings.callableTarget(for: row.0) == nil)
            #expect(badSema.bindings.exprType(for: row.0) == badSema.types.errorType)
        }
    }
}
