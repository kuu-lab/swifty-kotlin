import Foundation
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

private func makeUniformNumericConditionalFixture(
    directory: URL, imported: Bool
) throws -> (context: (String) -> CompilationContext, calls: (CompilationContext) throws -> [ExprID]) {
    let library = directory.appendingPathComponent("AmbiguityOwners.kklib")
    let providerPath = "/virtual/ambiguity-owner.kt"
    let path = "/virtual/ambiguity-consumer.kt"
    let provider = """
    package provider
    interface Left
    interface Right
    class Both : Left, Right
    class Bag<T>
    fun <R> choose(marker: Left, initial: R, op: (R) -> R): String = "left"
    fun <R> choose(marker: Right, initial: R, op: (R) -> R): String = "right"
    """
    if imported {
        let producer = CompilerTestSupport.makeCompilationContext(
            inputs: [providerPath], moduleName: "AmbiguityOwners", emit: .library,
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
            searchPaths: imported ? [library.path] : [],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(("package client\nimport provider.*\n" + body).utf8))
        return ctx
    }
    func calls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path,
                  case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "choose" else { return nil }
            return id
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
    return (context, calls)
}

@Suite(.serialized)
struct ExplicitNumericConditionalContextTests {
    @Test(arguments: [false, true])
    func explicitUniformConditionalKeepsOrdinaryRanking(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (context, calls) = try makeUniformNumericConditionalFixture(directory: directory, imported: imported)
        let legal = context("""
        fun a(marker:Left,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(marker=marker,initial=if(flag) -1 else 1,op=fixed)
        fun b(marker:Right,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(marker=marker,initial=if(flag) -1 else 1,op=fixed)
        fun c(marker:Left,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(marker,if(flag) 0 else 1,fixed)
        fun d(marker:Right,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(marker,if(flag) 0 else 1,fixed)
        """)
        try runSema(legal)
        let ls = try #require(legal.sema)
        let legalCalls = try calls(legal)
        #expect(legalCalls.count == 4)
        #expect(!legal.diagnostics.hasError, "\(legal.diagnostics.diagnostics)")
        for (index, call) in legalCalls.enumerated() {
            let selected = ls.bindings.callBinding(for: call)
            #expect(selected != nil)
            guard let selected,
                  let signature = ls.symbols.functionSignature(for: selected.chosenCallee),
                  let first = signature.parameterTypes.first,
                  case let .classType(marker) = ls.types.kind(of: first)
            else { continue }
            #expect(ls.symbols.symbol(marker.classSymbol)?.fqName.map(legal.interner.resolve) ==
                ["provider", index % 2 == 0 ? "Left" : "Right"])
            #expect(selected.parameterMapping == [0: 0, 1: 1, 2: 2])
            #expect(selected.substitutedTypeArguments == [ls.types.longType])
            #expect(ls.bindings.exprType(for: call) == ls.types.stringType)
            #expect(ls.bindings.callableTarget(for: call) == .symbol(selected.chosenCallee))
        }
        let invalid = context("""
                fun explicitAmbiguous(both:Both,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(both,if(flag) 0 else 1,fixed)
        """)
        try runSema(invalid)
        let sema = try #require(invalid.sema)
        let ast = try #require(invalid.ast)
        let badCalls = try calls(invalid)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(badCalls.count == 1)
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0003"], "\(errors)")
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(badCalls.compactMap { ast.arena.exprRange($0) }))
        for call in badCalls {
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.callableTarget(for: call) == nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        }
        let malformed = context("""
        fun fixed(marker:Left,flag:Boolean,number:Int,op:(Long)->Long):String =
            choose<Long>(marker,if(flag) number else 1,op)
        fun overflow(marker:Left,flag:Boolean,op:(Byte)->Byte):String =
            choose<Byte>(marker,if(flag) 128 else 0,op)
        fun wrongCallback(marker:Left,flag:Boolean,op:(String)->String):String =
            choose<Long>(marker,if(flag) 0 else 1,op)
        """)
        try runSema(malformed)
        let ms = try #require(malformed.sema)
        let ma = try #require(malformed.ast)
        let malformedCalls = try calls(malformed)
        let malformedErrors = malformed.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(malformedCalls.count == 3)
        #expect(Set(malformedErrors.compactMap(\.primaryRange)) == Set(malformedCalls.compactMap { ma.arena.exprRange($0) }))
        for call in malformedCalls {
            #expect(ms.bindings.callBinding(for: call) == nil)
            #expect(ms.bindings.callableTarget(for: call) == nil)
            #expect(ms.bindings.exprType(for: call) == ms.types.errorType)
        }
    }
}

@Suite(.serialized)
struct ImplicitNumericConditionalConsensusTests {
    @Test(arguments: [false, true])
    func implicitUniformConditionalKeepsOrdinaryRanking(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (context, calls) = try makeUniformNumericConditionalFixture(directory: directory, imported: imported)
        let legal = context("""
        fun a(marker:Left,flag:Boolean,fixed:(Long)->Long):String = choose(marker,if(flag) 0 else 1,fixed)
        fun b(marker:Right,flag:Boolean,fixed:(Long)->Long):String = choose(marker,if(flag) 0 else 1,fixed)
        fun c(marker:Left,flag:Boolean,fixed:(Long)->Long):String = choose(op=fixed,initial=if(flag) -1 else 1,marker=marker)
        fun d(marker:Right,flag:Boolean,fixed:(Long)->Long):String {
            val local:(Long)->Long = fixed
            return choose(marker,if(flag) 0 else 1,local)
        }
        """)
        try runSema(legal)
        let ls = try #require(legal.sema)
        let legalCalls = try calls(legal)
        #expect(legalCalls.count == 4)
        #expect(!legal.diagnostics.hasError, "\(legal.diagnostics.diagnostics)")
        for (index, call) in legalCalls.enumerated() {
            let selected = ls.bindings.callBinding(for: call)
            #expect(selected != nil)
            guard let selected,
                  let signature = ls.symbols.functionSignature(for: selected.chosenCallee),
                  let first = signature.parameterTypes.first,
                  case let .classType(marker) = ls.types.kind(of: first)
            else { continue }
            #expect(ls.symbols.symbol(marker.classSymbol)?.fqName.map(legal.interner.resolve) ==
                ["provider", index % 2 == 0 ? "Left" : "Right"])
            #expect(selected.parameterMapping == (index == 2 ? [0: 2, 1: 1, 2: 0] : [0: 0, 1: 1, 2: 2]))
            #expect(selected.substitutedTypeArguments == [ls.types.longType])
            #expect(ls.bindings.exprType(for: call) == ls.types.stringType)
            #expect(ls.bindings.callableTarget(for: call) == .symbol(selected.chosenCallee))
        }
        let invalid = context("""
        fun ambiguous(both:Both,flag:Boolean,fixed:(Long)->Long):String = choose(both,if(flag) 0 else 1,fixed)
        fun explicitAmbiguous(both:Both,flag:Boolean,fixed:(Long)->Long):String = choose<Long>(both,if(flag) 0 else 1,fixed)
        """)
        try runSema(invalid)
        let sema = try #require(invalid.sema)
        let ast = try #require(invalid.ast)
        let badCalls = try calls(invalid)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(badCalls.count == 2)
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0003", "KSWIFTK-SEMA-0003"], "\(errors)")
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(badCalls.compactMap { ast.arena.exprRange($0) }))
        for call in badCalls {
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.callableTarget(for: call) == nil)
            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        }
    }
}
